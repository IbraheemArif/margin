import Foundation
import MarginUI

/// Where words with capitals stand together that can be somebody, and what of them is a company, a label or a month.
extension NameReasons {
  func isLarge(_ index: Int) -> Bool {
    let token = text.tokens[index]
    if token.isWeb || token.isRoman || token.small.hasSuffix("n't") || isBrokenWord(index) { return false }
    // *KM/H*, *N/A*
    if token.plain.count < 5, token.plain.contains("/") { return false }
    return token.hasLetter && !token.hasDigit && token.isLarge && !isTaken(index) && token.plain.count < 40
      && !token.text.contains(where: { "@_=".contains($0) })
      && (token.isInitial || !AskedFor.numberWords.contains(token.small))
  }

  /// *Conservation Serv-* and *ices* in the next line: a word that everybody uses, in two pieces.
  private func isBrokenWord(_ index: Int) -> Bool {
    let token = text.tokens[index]
    guard token.text.last.map({ "-\u{AD}\u{2010}".contains($0) }) == true, index + 1 < text.tokens.count else {
      return false
    }
    let next = text.tokens[index + 1]
    guard next.hasLetter, !next.isLarge, next.gap != .space else { return false }
    let whole = Token(token.plain + next.plain, in: token.area, line: token.line)
    return words.isCommon(whole) || words.isProper(whole)
  }

  func isTitle(_ index: Int) -> Bool { places.isTitle(index) }

  /// Words with capitals that stand together, with *de la* between them. A comma ends one, and a title begins one.
  func runs(in passage: Range<Int>) -> [Range<Int>] {
    var runs: [Range<Int>] = []
    var index = passage.lowerBound
    while index < passage.upperBound {
      guard isLarge(index) else {
        index += 1
        continue
      }
      var end = index + 1
      while end < passage.upperBound {
        let token = text.tokens[end]
        let before = text.tokens[end - 1]
        guard token.gap == .space || token.gap == .broken, token.front == nil, !before.isPossessive,
          !before.isEnd || before.back == "." && isTitle(end - 1)
        else { break }
        if isLarge(end) {
          if isTitle(end), !isTitle(end - 1) { break }
          // Two whole names under each other in a column are two people.
          if token.gap == .broken, end - index > 1, isNextEntry(end, in: passage) { break }
          // In a list of names each line is another one. In a narrow cell *Rosa* can stand over *Miller*.
          if token.gap == .broken, before.text.last != "-", entries.heads.contains(text.cellOfToken[end - 1]),
            text.cells[text.cellOfToken[end - 1]].tokens.count > 1 || words.firstName(token) != nil
          {
            break
          }
          end += 1
          continue
        }
        // *Ana Ruiz y Pablo Sanz* are two.
        if ["y", "e"].contains(token.small), end - index > 1, end + 2 < passage.upperBound,
          words.isName(text.tokens[end + 1]),
          isLarge(end + 2)
        {
          break
        }
        // *Ana de la Paz*
        guard let next = (end..<min(end + 4, passage.upperBound)).first(where: { !isBetween($0) }), next > end,
          isLarge(next),
          text.tokens[next].gap == .space || text.tokens[next].gap == .broken
        else { break }
        end = next
      }
      runs.append((isTitle(index) ? index : withSmallBeginning(index, in: passage))..<end)
      index = end
    }
    return runs
  }

  /// Whether a line of a narrow cell has a whole name by itself, and the one before it wasn't broken in the middle of a word.
  func isNextEntry(_ index: Int, in passage: Range<Int>) -> Bool {
    let cell = text.cells[text.cellOfToken[index]]
    return cell.area.width < cell.height * 14 && cell.tokens.count > 1 && isLarge(index + 1)
      && text.tokens[index - 1].text.last != "-"
  }

  func isBetween(_ index: Int) -> Bool {
    let token = text.tokens[index]
    return !token.isEnd && WordKinds.particles.contains(token.small)
  }

  /// *da Costa*, *van der Meer*
  func withSmallBeginning(_ index: Int, in passage: Range<Int>) -> Int {
    var start = index
    while start > passage.lowerBound, isBetween(start - 1), !text.tokens[start - 1].isLarge,
      !WordKinds.and.contains(text.tokens[start - 1].small),
      text.tokens[start].gap == .space, words.isName(text.tokens[index])
    {
      start -= 1
    }
    return start
  }

  /// *Miller & Son*, *Miller & Baker Solicitors*
  func isWithPartners(_ end: Int, in passage: Range<Int>) -> Bool {
    guard end + 1 < passage.upperBound, ["&", "+"].contains(text.tokens[end].text), text.isJoined(end),
      text.isJoined(end + 1)
    else { return false }
    let next = (end + 1..<min(end + 5, passage.upperBound)).prefix {
      text.tokens[$0].isLarge && ($0 == end + 1 || text.isJoined($0))
    }
    return next.contains { index in
      let small = text.tokens[index].small
      return WordKinds.partners.contains(small)
        || WordKinds.isOfCompany(text.tokens[index]) && !WordKinds.eitherCompany.contains(small)
    }
  }

  /// Where the name of a company ends, if a run begins with one: *MILLER DENTAL GROUP PAYROLL*. The words that only
  /// companies have in their name say so.
  func endOfCompany(in run: Range<Int>) -> Int? {
    guard run.count > 1 else { return nil }
    let last = run.last { index in
      let small = text.tokens[index].small
      return WordKinds.isOfCompany(text.tokens[index]) && !WordKinds.eitherCompany.contains(small)
    }
    guard let last else { return nil }
    guard last == run.lowerBound else { return last + 1 }
    // *Hotel Miramar Playa*, but not *Finance Director Tobiah Renshaw*.
    let isRole = run.dropFirst().contains {
      WordKinds.roles.contains(text.tokens[$0].small) || words.isLabel(text.tokens[$0])
    }
    return isRole ? nil : run.upperBound
  }

  /// Without what forms and sentences write with capitals as well: *Landlord Miller*, *PAYROLL MILLER JOHN*.
  func parts(of run: Range<Int>, isNamed: Bool) -> [Range<Int>] {
    let isAnswer = labels.asking(at: run.lowerBound, reach: 1).contains {
      $0.answer == .kind(.name) || $0.answer == .somebody
    }
    var parts: [Range<Int>] = []
    var start: Int?
    for index in run {
      if isApart(index, in: run, isAnswer: isAnswer), !(isNamed && index == run.lowerBound) {
        if let begun = start { parts.append(begun..<index) }
        start = nil
      } else if start == nil {
        start = index
      }
    }
    if let start { parts.append(start..<run.upperBound) }
    return parts.map { trimmed($0) }.filter { !$0.isEmpty }
  }

  func isApart(_ index: Int, in run: Range<Int>, isAnswer: Bool) -> Bool {
    let token = text.tokens[index]
    // *DE LA ROCHA*
    if isBetween(index), index + 1 < run.upperBound { return false }
    // *CARLA A MILLER*
    if token.isInitial, index > run.lowerBound, index + 1 < run.upperBound,
      text.tokens[index - 1].isLoud && text.tokens[index + 1].isLoud || isAnswer
    {
      return false
    }
    // Where a name is asked for, *Branch* and *Page* are what somebody is called.
    if isAnswer, LabelWords.either.contains(token.small) { return false }
    // *Mein Sohn Anton*, *DAYTON OH*
    if WordKinds.kin.contains(token.small) && !isTitle(index) || WordKinds.states.contains(token.plain) { return true }
    // *May Miller*, but not *3 May* and not *May 2027*.
    if WordKinds.months.contains(token.small), index + 1 < run.upperBound, !words.isLabel(text.tokens[index + 1]) {
      return index > run.lowerBound
    }
    return words.isLabel(token) || labels.isLabelled(index) && words.firstName(token) == nil
  }

  /// Without *de* at the end, and without a word of the language before the first name: *Both Anna Miller*.
  func trimmed(_ part: Range<Int>) -> Range<Int> {
    var (start, end) = (part.lowerBound, part.upperBound)
    while end > start, isBetween(end - 1), !text.tokens[end - 1].isLarge { end -= 1 }
    // *Thanks Becky*
    if end - start == 2, words.isCommon(text.tokens[start]), words.firstName(text.tokens[start]) == nil,
      words.firstName(text.tokens[start + 1]) == .name,
      !text.tokens[start].isLoud, !isInsideSentence(start), !text.tokens[start].isInitial
    {
      start += 1
    }
    if end - start > 2, let first = (start..<end).first(where: { words.firstName(text.tokens[$0]) != nil }),
      first > start,
      (start..<first).allSatisfy({ words.isCommon(text.tokens[$0]) && !text.tokens[$0].isInitial && !isBetween($0) })
    {
      start = first
    }
    return start..<end
  }
}
