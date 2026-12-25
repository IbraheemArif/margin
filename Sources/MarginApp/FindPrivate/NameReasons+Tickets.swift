import Foundation
import MarginUI

/// Names on tickets, as `NamePlaces.ticket(at:in:)` tells them: *ELLIS/NORA MAE MRS*.
extension NameReasons {
  /// Those that are surely somebody by themselves. With the others it is enough if one side is, see `NamePlaces.whole`.
  func tickets(in passage: Range<Int>) -> [Candidate] {
    passage.dropLast().compactMap { family in
      guard let tokens = places.ticket(at: family, in: passage), !tokens.contains(where: isTaken) else { return nil }
      let hasTitle = places.isTicketTitle(text.tokens[tokens.upperBound - 1])
      let given = family + 1..<(hasTitle ? tokens.upperBound - 1 : tokens.upperBound)
      let sides = [text.tokens[family], text.tokens[family + 1]]
      let isCalled = given.contains { index in
        let token = text.tokens[index]
        return words.firstName(token) != nil && !words.isLabel(token) || isTwoNames(token)
      }
      let unknown = sides.count { words.isUnknown($0) && !words.isProper($0) }
      // *INPUT/OUTPUT* and *CT/MRI* are two words, and somebody only if the page says so in another way.
      guard hasTitle || isCalled || unknown > 0 && sides.allSatisfy(words.canBeSaid) else { return nil }
      var reasons = [reason(.wayOfWriting, .fair)] + labelled(tokens.lowerBound, end: tokens.upperBound, in: passage)
      if hasTitle { reasons.append(reason(.title, .strong)) }
      if isCalled { reasons.append(reason(.firstName, .fair)) }
      if words.isEnglish, unknown > 0 { reasons.append(reason(.unknownWord, unknown == 2 ? .fair : .weak)) }
      if tokens.contains(where: recognised.people.contains) { reasons.append(reason(.recogniser, .fair)) }
      guard reasons.weight(for: .name) >= [Reason].enough else { return nil }
      let name = PersonName(
        given: given.map { text.tokens[$0].plain }, family: (tokens.lowerBound...family).map { text.tokens[$0].plain })
      return Candidate(tokens: tokens, titles: 0, name: name, reasons: reasons)
    }
  }

  /// *ANNALENA*, *OLIVEROSE*: a ticket has no room for the space.
  private func isTwoNames(_ token: Token) -> Bool {
    guard words.isUnknown(token), token.small.count > 5 else { return false }
    return (3...token.small.count - 3).contains { count in
      FirstNames.kind(String(token.small.prefix(count))) != nil
        && FirstNames.kind(String(token.small.dropFirst(count))) != nil
    }
  }
}
