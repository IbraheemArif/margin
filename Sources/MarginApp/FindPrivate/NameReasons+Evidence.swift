import Foundation
import MarginUI

/// What speaks for and against a few words being somebody: how they are written, what is known of them, and what stands
/// around them.
extension NameReasons {
  // MARK: What is known of the words themselves

  func writing(_ tokens: Range<Int>, isLoud: Bool) -> [Reason] {
    let all = tokens.filter { !isBetween($0) || text.tokens[$0].isLarge }.map { text.tokens[$0] }
    let others = all.filter { !$0.isInitial }
    var reasons: [Reason] = []
    let known = [all.first, all.last].compactMap(\.self).compactMap { words.firstName($0) }
    if known.contains(.name), !isLoud || (all.map(\.plain.count).max() ?? 0) > 3 {
      reasons.append(reason(.firstName, .fair))
    } else if !known.isEmpty {
      reasons.append(reason(.firstName, .weak))
    }
    // *American Indian* and *Puerto Rican* are in the dictionary, with a capital.
    let unknown = others.count { words.isUnknown($0) && !words.isProper($0) }
    let hasBetween = tokens.contains(where: isBetween)
    if all.count > 1, all.count < 6 {
      let isKnown = words.firstName(all[0]) != nil
      let hasInitial = others.count < all.count && !others.isEmpty
      if hasBetween, unknown > 0, isKnown || hasInitial {
        reasons.append(reason(.wayOfWriting, .strong))
      } else if isKnown || hasInitial {
        reasons.append(reason(.wayOfWriting, .fair))
      }
    }
    if unknown > 0, let weight = weightOfUnknown(all, others: others.count, unknown: unknown, isLoud: isLoud) {
      reasons.append(reason(.unknownWord, weight))
    }
    // In the middle of a sentence only somebody or something with a name has a capital, but for the nouns of German.
    let isProper = unknown == others.count && !words.hasLargeNouns && !isLoud
    let isInside = isInsideSentence(tokens.lowerBound) || all.count > 1 && isBeforeSentence(tokens.upperBound - 1)
    // *Please tell Philippa by Friday*
    let isFirstName =
      all.count == 1 && known.contains(.name) && !isLoud && (isInside || isBeforeSentence(tokens.upperBound - 1))
    if isProper && isInside && (all.count == 1 || !words.isEnglish) || isFirstName {
      reasons.append(reason(.capital, .fair))
    }
    return reasons
  }

  /// What it says that no dictionary has some of the words. There is only one of English, which knows no word of another
  /// language either.
  func weightOfUnknown(_ all: [Token], others: Int, unknown: Int, isLoud: Bool) -> Reason.Weight? {
    let isAll = unknown == others && (2...3).contains(unknown)
    let hasPoint = all.contains { $0.isInitial && $0.back == "." }
    if isLoud { return isAll || hasPoint || others < all.count ? .fair : .weak }
    guard words.isEnglish else { return isAll || hasPoint ? .fair : nil }
    return isAll ? .strong : hasPoint || others == 2 ? .fair : .weak
  }

  /// Whether a sentence goes on behind a word, with a small one.
  func isBeforeSentence(_ index: Int) -> Bool {
    let next = index + 1
    guard next < text.tokens.count, text.isJoined(next), !text.tokens[index].isEnd || text.tokens[index].back == ","
    else { return false }
    return text.tokens[next].hasLetter && !text.tokens[next].isLarge
  }

  func isInsideSentence(_ index: Int) -> Bool {
    guard index > 0, text.tokens[index].gap == .space || text.tokens[index].gap == .broken else { return false }
    let before = text.tokens[index - 1]
    return before.hasLetter && !before.isLarge && !(before.isEnd && before.back != ",")
      || WordKinds.and.contains(before.small)
  }

  // MARK: What stands around it

  private static let years = WordKinds.words("years year yrs yr ans an jahre jahr j anos anni jaar months mois monate")

  func context(of part: Range<Int>, titles: Int, in passage: Range<Int>) -> [Reason] {
    var reasons: [Reason] = []
    let start = part.lowerBound - titles
    let before =
      start > passage.lowerBound && ![.line, .passage].contains(text.tokens[start].gap) ? text.tokens[start - 1] : nil
    if titles > 0 {
      let isWeak = (start..<part.lowerBound).allSatisfy { WordKinds.weakTitles.contains(text.tokens[$0].small) }
      reasons.append(reason(.title, isWeak ? .fair : .strong))
    }
    if let before {
      if WordKinds.greetings.contains(before.small), !before.isEnd { reasons.append(reason(.greeting, .strong)) }
      if WordKinds.kin.contains(before.small), before.back == nil || before.back == "," {
        reasons.append(reason(.kin, .strong))
      }
      if places.isDealing(start - 1, isTaken: isTaken, in: passage) { reasons.append(reason(.dealing, .strong)) }
      if WordKinds.beforeTo.contains(before.small), before.isLoud { reasons.append(reason(.dealing, .strong)) }
      if WordKinds.doneBy.contains(before.small), !before.isEnd || before.back == "," {
        reasons.append(reason(.dealing, .fair))
      }
    }
    if entries.isHead(start) { reasons.append(reason(.alike, .strong)) }
    reasons += labelled(start, end: part.upperBound, in: passage)
    reasons += behind(part.upperBound, in: passage)
    if isAlone(places.whole(start..<part.upperBound, in: passage), in: passage) {
      if isOverAddress(part.upperBound) { reasons.append(reason(.overAddress, .strong)) }
      if isAfterFarewell(start) { reasons.append(reason(.signature, .strong)) }
    }
    return reasons
  }

  func labelled(_ start: Int, end: Int, in passage: Range<Int>) -> [Reason] {
    let asked = labels.asking(at: start, reach: 1)
    guard let place = asked.first?.place else { return [] }
    // *Note for applicant: Enter your name as …* begins a sentence.
    if end - start == 1, isBeforeSentence(start), words.isCommon(text.tokens[start]),
      words.firstName(text.tokens[start]) == nil
    {
      return []
    }
    let isAsked = asked.contains { $0.answer == .kind(.name) || $0.answer == .somebody }
    // *From*, *Contact* and *Owner* stand before offices as often as before people.
    let mayBeAsked = asked.contains { $0.answer == .anybody }
    if place == .inLine {
      if mayBeAsked, text.tokens[start - 1].back == ":" { return [reason(.label, .strong)] }
      // *Vehicle* over *Toyota Yaris*
      if asked.allSatisfy({ $0.answer.isNobodys }), text.tokens[start].gap == .line, labels.beginsLine(before: start) {
        return [objection(.notPrivateLabel, .strong)]
      }
      guard isAsked else { return [] }
      let label = start - 1
      // *Tenant: Miller*, or a line that begins with it. In a sentence *from* and *patient* say little.
      // In *Employee EI premiums* and *Member FDIC* nobody is named.
      let isShort = end - start == 1 && text.tokens[start].isLoud && text.tokens[start].plain.count < 5
      let isLabel = text.tokens[label].back == ":" || labels.beginsLine(before: start) && !isShort
      return [reason(.label, isLabel ? .certain : .fair)]
    }
    // The answer is all that stands there, up to a comma, and not the beginning of a sentence.
    let cell = text.cells[text.cellOfToken[start]]
    let isFirst =
      start == cell.tokens.lowerBound
      || cell.tokens.count < 9 && text.tokens[start - 1].isEnd && words.isName(text.tokens[start])
    let next = end < passage.upperBound ? text.tokens[end] : nil
    let isWhole =
      next.map { $0.gap == .line || $0.isLarge || text.tokens[end - 1].isEnd || !$0.hasLetter || $0.front != nil }
      ?? true
    guard isFirst, isWhole else { return [] }
    if isAsked {
      let isLater = asked.allSatisfy(\.isLater)
      // *EMPTY* and *Total* stand in the column of names as well.
      let isOther = end - start == 1 && words.isCommon(text.tokens[start]) && words.firstName(text.tokens[start]) == nil
      if place == .column, isOther { return [reason(.label, .weak)] }
      return [reason(.label, isLater ? .fair : place == .under ? .strong : .certain)]
    }
    if mayBeAsked { return [reason(.label, place == .under || place == .column ? .fair : .strong)] }
    let isOther = asked.allSatisfy { $0.answer.isNobodys }
    return isOther && place != .under ? [objection(.notPrivateLabel, .strong)] : []
  }

  /// What stands behind it: *(chair)*, *, Director*, *, my niece*, *, 6 years*, *, born …*
  func behind(_ end: Int, in passage: Range<Int>) -> [Reason] {
    guard end < passage.upperBound else { return [] }
    let (last, next) = (text.tokens[end - 1], text.tokens[end])
    guard last.back == "," || next.front == "(" || next.gap == .line, next.gap != .passage else { return [] }
    // What says it in the next line says nothing else there.
    if next.gap == .line, last.back != ",", text.cells[text.cellOfToken[end]].tokens.count > 6 || last.isEnd {
      return []
    }
    let few = text.tokens[end..<min(end + 4, passage.upperBound)]
    var segment: [Token] = []
    for token in few {
      if !segment.isEmpty, token.gap == .line { break }
      segment.append(token)
      if token.isEnd { break }
    }
    guard let first = segment.first else { return [] }
    if last.back == "," || next.front == "(", first.hasDigit,
      segment.dropFirst().first.map({ Self.years.contains($0.small) }) == true
    {
      return [reason(.age, .strong)]
    }
    if last.back == "," || next.front == "(", labels.asks(.kind(.birth), at: end) || DateReasons.isBorn(end, in: text) {
      return [reason(.age, .strong)]
    }
    if WordKinds.kin.contains(first.small) && next.front == "("
      || WordKinds.owners.contains(first.small)
        && segment.dropFirst().first.map({ WordKinds.kin.contains($0.small) }) == true
    {
      return [reason(.kin, .strong)]
    }
    // *, Head of Design*, *, Notary Public*
    let role = segment.first { WordKinds.roles.contains($0.small) }
    guard role != nil,
      segment.allSatisfy({ $0.isLarge || ["of", "de", "the", "der", "and"].contains($0.small) || next.front == "(" })
        || first.small == role?.small
    else { return [] }
    return [reason(.role, .strong)]
  }

  /// Nothing else stands on its line.
  func isAlone(_ tokens: Range<Int>, in passage: Range<Int>) -> Bool {
    let cell = text.cells[text.cellOfToken[tokens.lowerBound]]
    return cell.tokens.lowerBound == tokens.lowerBound && cell.tokens.upperBound == tokens.upperBound
  }

  func isOverAddress(_ next: Int) -> Bool {
    // Up to two more lines of the same letterhead can stand between: *Mr Jan Miller*, *Miller Ltd*.
    var line = next
    for _ in 0..<2 {
      guard line < text.tokens.count, text.tokens[line].gap == .line || text.tokens[line].gap == .broken else {
        return false
      }
      if isAddress(line) { return true }
      line = text.cells[text.cellOfToken[line]].tokens.upperBound
    }
    return false
  }

  /// The first line behind a farewell, and the next one if it says the name again: the hand and then the print.
  func isAfterFarewell(_ start: Int) -> Bool {
    let cell = text.cellOfToken[start]
    func isFarewell(_ index: Int) -> Bool {
      guard index >= 0, text.cells[index].tokens.count < 7 else { return false }
      let said = text.tokens[text.cells[index].tokens].map(\.small).joined(separator: " ")
      return WordKinds.farewells.contains {
        said == $0 || said.hasPrefix($0 + " ") && text.cells[index].tokens.count < 5
      }
    }
    if isFarewell(cell - 1) { return true }
    guard cell > 1, isFarewell(cell - 2) else { return false }
    let mine = Set(text.tokens[text.cells[cell].tokens].map(\.small))
    return text.tokens[text.cells[cell - 1].tokens].contains { mine.contains($0.small) }
  }

  // MARK: What speaks against it

  private static let noAnswers = WordKinds.words(
    "yes no none n/a na unknown same various cash other others nobody nil tbd tbc see as empty vacant ja nein leer frei oui non vide libre si aucun keine"
  )

  func against(
    _ tokens: Range<Int>, isNamed: Bool, isAsked: Bool, in passage: Range<Int>
  ) -> [Reason] {
    let all = tokens.map { text.tokens[$0] }
    var reasons: [Reason] = []
    let next =
      tokens.upperBound < passage.upperBound && ![.line, .passage].contains(text.tokens[tokens.upperBound].gap)
        && !all[all.count - 1].isEnd ? text.tokens[tokens.upperBound] : nil
    if !isNamed {
      let isCompany = all.contains(where: WordKinds.isOfCompany)
      if isCompany {
        reasons.append(
          objection(.companyWord, all.contains { WordKinds.eitherCompany.contains($0.small) } ? .strong : .certain))
      }
      let places = [all.last].compactMap(\.self).filter { all.count > 1 && WordKinds.places.contains($0.small) }
      if let place = places.first {
        // *Anna Hill* is somebody, and *Church Hill* a street.
        let isEither =
          WordKinds.eitherPlace.contains(place.small) && all.count { WordKinds.places.contains($0.small) } == 1
        if !isEither || words.firstName(all[0]) != .name {
          reasons.append(objection(.placeWord, isEither ? .strong : .certain))
        }
      }
      if all.contains(where: { terms.contains($0.small) }), !all.contains(where: { words.firstName($0) == .name }) {
        // *Il Locatore* beside *La Conduttrice*: with the article it is no answer to anything.
        let articles = WordKinds.articles[words.language] ?? []
        let hasArticle =
          articles.contains(all[0].small)
          || tokens.lowerBound > passage.lowerBound && articles.contains(text.tokens[tokens.lowerBound - 1].small)
        reasons.append(objection(.article, hasArticle ? .certain : .strong))
      }
      // *Puerto Rico*, *Nevada*. *Georgia* is somebody as well.
      let said = all.map(\.small).joined(separator: " ")
      if AddressWords.stateNames.contains(said) || AddressWords.countries.contains(said) || said == "puerto rico",
        words.firstName(all[0]) == nil
      {
        reasons.append(objection(.placeWord, .strong))
      }
      // *H. Baker* is written like a name, and says who it is only with another place.
      let isAlone = all.count == 1
      if all.allSatisfy({
        (words.isCommon($0) || isAlone && words.isProper($0)) && words.firstName($0) == nil
          && !($0.isInitial && $0.back == ".")
      }) {
        // *Rosa Baker, gardener* is somebody because of what stands around it.
        let isNoAnswer = all.count == 1 && Self.noAnswers.contains(all[0].small)
        reasons.append(objection(.everydayWord, isNoAnswer ? .certain : isAsked ? .weak : .strong))
      }
      if tokens.lowerBound > passage.lowerBound, WordKinds.saints.contains(text.tokens[tokens.lowerBound - 1].small) {
        reasons.append(objection(.placeWord, .certain))
      }
      if WordKinds.saints.contains(all[0].small), all.count > 1 { reasons.append(objection(.placeWord, .strong)) }
    }
    if let next {
      // *Rose Fixed 9*, *Wood 4417*
      if next.hasDigit, !isNamed, all.count < 3, all.allSatisfy({ words.isCommon($0) }) {
        reasons.append(objection(.everydayWord, .fair))
      }
    }
    return reasons
  }
}
