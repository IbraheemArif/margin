import Foundation
import MarginCore

/// What stands around a name on a page: the titles that belong to it, and the words that make something else of it.
struct NamePlaces {
  let text: PageText
  let words: WordSense

  func isTitle(_ index: Int) -> Bool {
    let token = text.tokens[index]
    // *mevrouw Van der Linden*
    if !token.isLarge {
      return WordKinds.smallTitles.contains(token.small) && index + 1 < text.tokens.count && text.isJoined(index + 1)
        && text.tokens[index + 1].isLarge && !token.isEnd
    }
    // *M. Petit* is a man in French, *D. Quintero* one in Spanish, and both are initials elsewhere.
    if token.small == "m" { return words.language == .french && token.back == "." }
    if token.small == "d" { return [.spanish, .portuguese].contains(words.language) && token.back == "." }
    // *Coach: Miller* has a label, and *Registered Nurse, Miller Clinic* a job.
    guard WordKinds.titles.contains(token.small), !token.isInitial, token.back != ":", token.back != "," else {
      return false
    }
    // *DR* and *MS* in capitals are, and *SR* and *PAN* are something else more often.
    return !token.isLoud || ["mr", "ms", "dr"].contains(token.small)
      || token.small.count > 2 && !WordKinds.weakTitles.contains(token.small)
  }

  /// Where the titles begin that stand before a name: *Dr. med. Renate Vollmer*, *M. ou Mme Vasseur*, *Mr & Mrs D. Miller*.
  func beginning(of name: Int, in passage: Range<Int>) -> Int {
    var (start, best) = (name, name)
    // The title of *ELLIS/NORA MRS* is hers, and not that of what stands behind it.
    while start > passage.lowerBound, text.isJoined(start), start > name - 5,
      ticket(around: start - 1..<start, in: passage) == nil
    {
      let before = text.tokens[start - 1]
      let isPart = WordKinds.titleParts.contains(before.small) || ["&", "+", "/"].contains(before.text)
      guard isTitle(start - 1) || isPart else { break }
      start -= 1
      if isTitle(start) { best = start }
    }
    return best
  }

  /// With the titles before it and the degrees behind it: *Mr & Mrs D. Miller*, *Miller, Anna, MD*.
  func whole(_ tokens: Range<Int>, in passage: Range<Int>) -> Range<Int> {
    if let ticket = ticket(around: tokens, in: passage) {
      return min(ticket.lowerBound, tokens.lowerBound)..<max(ticket.upperBound, tokens.upperBound)
    }
    let start = beginning(of: tokens.lowerBound, in: passage)
    var end = tokens.upperBound
    while end < passage.upperBound, text.isJoined(end) {
      let token = text.tokens[end]
      // *Rosa Miller MRCVS*
      let isDegree =
        token.isLoud && token.plain.count > 2 && !text.tokens[tokens.lowerBound].isLoud
        && (!words.canBeSaid(token) || end > tokens.upperBound) && token.back != ":"
        && !(end + 1 < passage.upperBound && text.isJoined(end + 1) && text.tokens[end + 1].hasDigit)
      if isDegree {
        end += 1
        continue
      }
      guard WordKinds.suffixes.contains(token.small), token.isLarge, !token.isInitial,
        token.plain.count(where: \.isUppercase) > 1 || ["jr", "sr", "esq"].contains(token.small)
      else { break }
      end += 1
    }
    return start..<end
  }

  /// *TRANSFER TO …*, *payment from …*, and whoever stands right behind the number of an account that money went to.
  func isDealing(_ index: Int, isTaken: (Int) -> Bool = { _ in false }, in passage: Range<Int>) -> Bool {
    if WordKinds.toOrFrom.contains(text.tokens[index].small), index > passage.lowerBound {
      return WordKinds.beforeTo.contains(text.tokens[index - 1].small)
    }
    return isTaken(index) && text.tokens[index].hasDigit && !text.tokens[index].isEnd
      && text.tokens[index].line == text.tokens[index + 1].line
      && text.tokens[passage.lowerBound..<index].contains { WordKinds.beforeTo.contains($0.small) }
  }

  /// Where a name stands that was looked for, with everything that belongs to it. Nil if the words say something else here,
  /// because of what is written beside them: *Miller Street*, *MILLER'S BAKERY*. It takes away the place, and not the person.
  func place(of tokens: Range<Int>) -> Range<Int>? {
    let passage = text.passage(of: tokens.lowerBound)
    guard !tokens.dropFirst().contains(where: { text.tokens[$0].gap == .line }) else { return nil }
    // Somebody writes *Little* with a capital, and *a little* is a word. In capitals, addresses and *de la* it says nothing.
    guard
      tokens.allSatisfy({ index in
        let token = text.tokens[index]
        return token.isLarge || WordKinds.particles.contains(token.small) || Hidden.isAddress(token.text)
          || token.hasDigit
      })
    else { return nil }
    let whole = whole(tokens, in: passage)
    return whole.lowerBound == tokens.lowerBound && isSomethingElse(tokens, in: passage) ? nil : whole
  }

  private func isSomethingElse(_ tokens: Range<Int>, in passage: Range<Int>) -> Bool {
    if tokens.lowerBound > passage.lowerBound, text.isJoined(tokens.lowerBound) {
      if isDealing(tokens.lowerBound - 1, in: passage) { return false }
      let before = text.tokens[tokens.lowerBound - 1]
      if WordKinds.saints.contains(before.small), before.isLarge, !before.isEnd || before.back == "." { return true }
    }
    let last = text.tokens[tokens.upperBound - 1]
    guard tokens.upperBound < passage.upperBound, !last.isEnd, text.isJoined(tokens.upperBound) else { return false }
    let next = text.tokens[tokens.upperBound]
    guard next.front == nil, next.isLarge, !next.hasDigit else { return false }
    if last.isPossessive { return true }
    for index in tokens.upperBound..<min(passage.upperBound, tokens.upperBound + 3) {
      let token = text.tokens[index]
      guard token.isLarge, !token.hasDigit, index == tokens.upperBound || text.isJoined(index), token.front == nil
      else { break }
      if WordKinds.isOfCompany(token) || WordKinds.places.contains(token.small) { return true }
      if token.isEnd { break }
    }
    return false
  }

  // MARK: A first name by itself

  private static let notBefore = WordKinds.words(
    "a an the one this that no any some every each un une der die das ein eine el la le les")
  private static let beforeMonths = WordKinds.words(
    "in on of since until till by from to before after this last next every each early late mid during end between and")
  private static let verbs = WordKinds.words(
    "is was has had will would can could may might should does did asked said says wrote knows thinks wants needs lives works and or who isn't wasn't doesn't didn't hat ist war wird a est"
  )

  /// Whether a word that everybody uses is somebody here: *Rose will write to him*, but not *Mark the box* and not *Grace
  /// Period*.
  func isSomebody(_ index: Int) -> Bool {
    let token = text.tokens[index]
    let passage = text.passage(of: index)
    guard token.isLarge, !token.isLoud, token.front == nil || token.front == "(",
      !isSomethingElse(index..<index + 1, in: passage)
    else { return false }
    let next = index + 1 < passage.upperBound && text.isJoined(index + 1) ? text.tokens[index + 1] : nil
    let before = index > passage.lowerBound && text.isJoined(index) ? text.tokens[index - 1] : nil
    if let next, !token.isEnd, next.isLarge || next.hasDigit { return false }
    if WordKinds.months.contains(token.small),
      before.map({ $0.hasDigit || Self.beforeMonths.contains($0.small) }) ?? true
    {
      return false
    }
    // At the beginning of a sentence every word has a capital, so what follows has to say it.
    guard let before, !before.isEnd || before.back == "," || before.back == ")" else {
      guard let next else { return passage.count == 1 }
      return token.isPossessive || !token.isEnd && (Self.verbs.contains(next.small) || next.small.hasSuffix("ed"))
    }
    if before.isLarge {
      return isTitle(index - 1) || WordKinds.greetings.contains(before.small) || WordKinds.kin.contains(before.small)
    }
    return !Self.notBefore.contains(before.small)
  }
}
