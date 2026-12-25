import Foundation
import MarginUI

/// Towns, their states and their codes, which every country writes in its own way.
extension AddressReasons {
  func isBeforeCode(_ index: Int, in passage: Range<Int>) -> Bool {
    let run = capitals(from: index, atMost: 4, in: passage)
    return !run.isEmpty && (code(after: run, in: passage) != nil)
  }

  /// The code behind a town: *Derby DE1 9ZZ*, *Ottawa ON K1A 0B1*. Its first word can have been taken for a part of the
  /// town, because it is written with capitals too.
  private func code(after run: Range<Int>, in passage: Range<Int>) -> Int? {
    for start in [run.upperBound, run.upperBound - 1] where start > run.lowerBound && start < passage.upperBound {
      if let code = code(at: start, in: passage), !code.isBeforeTown { return start }
    }
    return nil
  }

  func town(at index: Int, isFirst: Bool, isAfterStreet: Bool, in passage: Range<Int>) -> Piece? {
    var run = capitals(from: index, atMost: 4, in: passage)
    guard !run.isEmpty else { return nil }
    // *Curitiba - PR, CEP 80999-000*
    let (sign, state) = (run.upperBound, run.upperBound + 1)
    if state + 1 < passage.upperBound, ["-", "–", "/"].contains(text.tokens[sign].text), text.tokens[state].isLoud,
      text.tokens[state].plain.count == 2,
      code(at: state + 1, in: passage) != nil
    {
      return Piece(kind: .town, tokens: run.lowerBound..<state + 1)
    }
    if let start = code(after: run, in: passage) {
      run = run.lowerBound..<start
      // Of a sentence only the word before the code is the town: *The office in Leeds LS1 9YZ*.
      let isTown = run.allSatisfy {
        !words.isLabel(text.tokens[$0]) || WordKinds.states.contains(text.tokens[$0].plain)
          || $0 > run.lowerBound && AddressWords.inTowns.contains(text.tokens[$0].small)
      }
      return isTown ? Piece(kind: .town, tokens: run) : nil
    }
    // *Terrebonne (Québec) J6W 9Z9*
    let province = run.upperBound
    if province + 1 < passage.upperBound, text.tokens[province].front == "(", text.tokens[province].back == ")",
      code(at: province + 1, in: passage) != nil
    {
      return Piece(kind: .town, tokens: run.lowerBound..<province + 1)
    }
    guard !isFirst, isStart(index, in: passage), run.count < 4, isStop(run.upperBound, in: passage),
      !run.contains(where: {
        // *St Ives*
        let isSaint = $0 == run.lowerBound && run.count > 1 && WordKinds.saints.contains(text.tokens[$0].small)
        return words.isLabel(text.tokens[$0]) && !isSaint || WordKinds.titles.contains(text.tokens[$0].small)
          || isCompany($0)
          || WordKinds.roles.contains(text.tokens[$0].small)
      }),
      !labels.isLabelled(index)
    else { return nil }
    let isAfterComma = text.tokens[index - 1].back == ","
    let isSomebody = run.count > 1 && words.firstName(text.tokens[index]) == .name
    // The state or the code in the next line, *Derby* over *DE1 9ZZ*.
    let next = run.upperBound
    let isBefore =
      next < passage.upperBound
      && (code(at: next, in: passage) != nil || WordKinds.states.contains(text.tokens[next].plain))
    guard
      isBefore || isAfterStreet && !isSomebody && (isAfterComma || run.contains { !words.isCommon(text.tokens[$0]) })
    else { return nil }
    // *Albany, NY* without a code.
    if next < passage.upperBound, WordKinds.states.contains(text.tokens[next].plain), code(at: next, in: passage) == nil
    {
      return Piece(kind: .town, tokens: run.lowerBound..<next + 1)
    }
    return Piece(kind: .town, tokens: run)
  }

  private func endOfState(at index: Int, in passage: Range<Int>) -> Int? {
    let one = text.tokens[index].small
    if AddressWords.stateNames.contains(one) { return index + 1 }
    guard index + 1 < passage.upperBound, isJoined(index + 1) else { return nil }
    return AddressWords.stateNames.contains(one + " " + text.tokens[index + 1].small) ? index + 2 : nil
  }

  /// - Parameter isNamed: The word before said that it is one. That is said once, and a page that says it a thousand times in
  ///   a row must not lead from each of them to the next.
  func code(at index: Int, in passage: Range<Int>, isNamed: Bool = false) -> Piece? {
    let token = text.tokens[index]
    // *CEP 80999-000*, *C.P. 46001*
    if !isNamed, ["cep", "cp", "c.p", "plz"].contains(token.small), index + 1 < passage.upperBound,
      let next = code(at: index + 1, in: passage, isNamed: true)
    {
      return Piece(
        kind: .code, tokens: index..<next.tokens.upperBound, weight: next.weight, isBeforeTown: next.isBeforeTown)
    }
    // *Las Cruces, New Mexico 88099*
    if token.isLarge, !token.isLoud, let end = endOfState(at: index, in: passage), end < passage.upperBound,
      text.tokens[end].gap != .passage, AddressWords.americanCode.isIn(text.tokens[end].plain)
    {
      return Piece(kind: .code, tokens: index..<end + 1, weight: .strong)
    }
    guard token.isLoud || token.hasDigit, token.front == nil || token.front == "-" else { return nil }
    let hasState = WordKinds.states.contains(token.plain) && !token.hasDigit
    let start = hasState ? index + 1 : index
    guard start < passage.upperBound, !hasState || text.tokens[start].gap != .passage else { return nil }
    for code in AddressWords.codes where code.states?.contains(token.plain) ?? true {
      let end = start + code.words.count
      guard end <= passage.upperBound,
        zip(code.words, start..<end).allSatisfy({
          $0.isIn(text.tokens[$1].plain) && !isTaken($1) && !text.tokens[$1].text.contains("%")
        }),
        (start + 1..<end).allSatisfy({ text.tokens[$0].gap != .passage && !text.tokens[$0 - 1].isEnd })
      else { continue }
      guard code.isBeforeTown else { return Piece(kind: .code, tokens: index..<end, weight: code.weight) }
      guard !hasState, !text.tokens[end - 1].isEnd, end < passage.upperBound, isJoined(end) else { continue }
      let town = capitals(from: end, atMost: 4, in: passage)
      guard !town.isEmpty, !words.isLabel(text.tokens[end]), text.tokens[end].plain.count > 2 else { continue }
      // At the beginning of its line, or behind a comma, it is one. In a sentence *12345 Items* isn't.
      let isLine = isStart(index, in: passage)
      let weight: Reason.Weight = code.weight == .fair && isLine && !words.isEnglish ? .strong : code.weight
      return Piece(kind: .code, tokens: index..<town.upperBound, weight: weight, isBeforeTown: true)
    }
    return nil
  }
}
