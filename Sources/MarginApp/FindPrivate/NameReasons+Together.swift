import CoreGraphics
import Foundation
import MarginUI

/// What people say about each other who are named together, and how somebody is told whose name is made of words that
/// everybody uses: *Olive Hart*, *Mark Wood*.
extension NameReasons {
  /// *Anna and Peter Miller* are two of one family.
  func addGivenNameBeforeFamily(_ all: inout [Candidate]) {
    for index in all.indices.dropLast() {
      let (one, other) = (all[index], all[index + 1])
      let (end, start) = (one.tokens.upperBound, other.tokens.lowerBound)
      guard one.name.saying.count == 1, let family = other.name.family,
        other.name.parts[family...].contains(where: { !$0.isBetween && !$0.isInitial }), start == end + 1,
        WordKinds.and.contains(text.tokens[end].small), other.weight >= [Reason].enough,
        words.firstName(text.tokens[end - 1]) != nil || words.isUnknown(text.tokens[end - 1])
      else { continue }
      all[index].name = PersonName(
        given: [one.name.parts[0].written], family: other.name.parts[family...].map(\.written))
      all[index].reasons.append(reason(.list, .strong))
    }
  }

  /// In a row of people everybody is somebody: *Anna Miller (chair), Rosa Baker, Grace Wood*.
  func addNeighbours(_ all: inout [Candidate]) {
    func isBeside(_ one: Candidate, _ other: Candidate) -> Bool {
      let between = one.tokens.upperBound..<max(other.tokens.lowerBound, one.tokens.upperBound)
      let isRow =
        one.tokens.last.map { text.tokens[$0].back == "," } == true
        || between.count > 0
          && between.allSatisfy { index in
            let token = text.tokens[index]
            return WordKinds.and.contains(token.small) || !token.hasLetter && !token.hasDigit || token.front == "("
              || token.back == ")"
              || token.text.hasSuffix("),")
          }
      return between.count < 3 && isRow && !between.contains { [.passage].contains(text.tokens[$0].gap) }
    }
    for _ in 0..<2 {
      for index in all.indices where all[index].weight < [Reason].enough {
        let isShaped = isShapedLikeName(all[index], isKnown: false)
        guard all[index].weight > 1 || isShaped else { continue }
        let beside = [index - 1, index + 1].filter { other in
          all.indices.contains(other) && all[other].weight >= [Reason].enough
            && (other < index ? isBeside(all[other], all[index]) : isBeside(all[index], all[other]))
        }
        guard !beside.isEmpty else { continue }
        // *Nora Ellis, Senior Buyer* is one, and *Nora Ellis and Olive Hart* are two, as are those between two others.
        let isJoined = beside.contains { other in
          let end = all[min(other, index)].tokens.upperBound
          return end < text.tokens.count && WordKinds.and.contains(text.tokens[end].small)
        }
        if isShaped, isShapedLikeName(all[index]) || beside.count == 2 || isJoined {
          addAlike(&all[index])
        } else if all[index].weight > 1 {
          all[index].reasons.append(reason(.list, .fair))
        }
      }
    }
  }

  // MARK: Names made of words

  /// What somebody is called first, and one or two words more that stand on no form, written like a name. By itself it says
  /// little, because *Rose Garden* and *Grace Period* are written like that too.
  ///
  /// - Parameter isKnown: What they are called first has to be known. Beside somebody it needn't be: nobody has a list of all
  ///   words that children are called after.
  func isShapedLikeName(_ one: Candidate, isKnown: Bool = true) -> Bool {
    let all = one.tokens.filter { !isBetween($0) }.map { text.tokens[$0] }
    guard (2...3).contains(all.count), let first = all.first, let last = all.last,
      words.firstName(first) != nil
        || !isKnown && all.count == 2 && first.plain.count > 2 && !words.isLabel(first)
          && !WordKinds.roles.contains(first.small) && !WordKinds.isOfCompany(first),
      !all.contains(where: \.isLoud), !last.isInitial
    else { return false }
    return all.dropFirst().allSatisfy { token in
      token.isInitial
        || token.plain.count > 2 && !words.isLabel(token) && !WordKinds.roles.contains(token.small)
          && !token.isPossessive
          && (!WordKinds.places.contains(token.small) || WordKinds.eitherPlace.contains(token.small))
          && (!WordKinds.isOfCompany(token) || WordKinds.eitherCompany.contains(token.small))
    }
  }

  /// Somebody stands beside it, and it is written as they are.
  private func addAlike(_ one: inout Candidate) {
    one.reasons += [reason(.list, .strong), reason(.wayOfWriting, .fair)]
    overrule(&one)
  }

  /// That everybody uses the words says little once something else says that it is somebody.
  func overrule(_ one: inout Candidate) {
    for index in one.reasons.indices
    where one.reasons[index].kind == nil && one.reasons[index].weight == .strong
      && [.everydayWord, .placeWord, .companyWord].contains(one.reasons[index].source)
    {
      one.reasons[index] = objection(one.reasons[index].source, .weak)
    }
  }

  private static let beforePeople = WordKinds.words(
    "for with by from to and or of that because when while if told asked met saw called named thanked between fur mit von an"
      + " und oder dass pour avec par de et ou que para con por y")
  /// Nobody does that with a thing.
  private static let onlyPeople = WordKinds.words("told asked met called named thanked")
  private static let doneFor = WordKinds.words("signed witnessed paid written")
  private static let afterPeople = WordKinds.words(
    "said says asked wrote writes thinks knows wants lives lived works worked agreed signed paid called told met moved")

  /// *Signed for Olive Hart in spring*: in the middle of a sentence only somebody or something with a name has capitals.
  func addThoseInSentences(_ all: inout [Candidate]) {
    guard !words.hasLargeNouns else { return }
    for index in all.indices
    where all[index].weight < [Reason].enough && isShapedLikeName(all[index], isKnown: false) {
      let tokens = all[index].tokens
      let passage = text.passage(of: tokens.lowerBound)
      let before =
        tokens.lowerBound > passage.lowerBound && text.isJoined(tokens.lowerBound)
        ? text.tokens[tokens.lowerBound - 1] : nil
      let last = text.tokens[tokens.upperBound - 1]
      let next =
        tokens.upperBound < passage.upperBound && text.isJoined(tokens.upperBound) && !last.isEnd
        ? text.tokens[tokens.upperBound] : nil
      // *Olive Hart said …* at the beginning of one.
      let isDoing = next.map { Self.afterPeople.contains($0.small) } == true
      let isNamed = before.map { !$0.isLarge && !$0.isEnd && Self.beforePeople.contains($0.small) } == true
      guard isDoing || isNamed && next?.isLarge != true && next?.hasDigit != true else { continue }
      // *signed for Olive Hart*, *told Olive Hart*
      let isSurely =
        isDoing || before.map { Self.onlyPeople.contains($0.small) } == true
        || tokens.lowerBound - 2 >= passage.lowerBound
          && Self.doneFor.contains(text.tokens[tokens.lowerBound - 2].small)
      guard isSurely || isShapedLikeName(all[index]) else { continue }
      all[index].reasons += [reason(.capital, .fair)] + (isSurely ? [reason(.dealing, .fair)] : [])
      overrule(&all[index])
    }
  }

  /// *Nora Ellis* and *Olive Hart* beside each other, or one under the other, and nothing else there.
  func addThoseInRows(_ all: inout [Candidate]) {
    // Whoever is all that a cell says.
    var alone: [Int: Int] = [:]
    for (index, one) in all.enumerated() {
      let cell = text.cellOfToken[one.tokens.lowerBound]
      if text.cells[cell].tokens == one.tokens.lowerBound - one.titles..<one.tokens.upperBound
        || text.cells[cell].tokens == one.tokens
      {
        alone[cell] = index
      }
    }
    guard alone.count > 1 else { return }
    let rows = PageText.rows(of: text.cells.map(\.area))
    var beside: [Int: [Int]] = [:]
    var isLine: Set<Int> = []
    for row in rows where (2...4).contains(row.count) && row.allSatisfy({ alone[$0] != nil }) {
      for cell in row { beside[cell] = row.filter { $0 != cell } }
      isLine.formUnion(row)
    }
    for (row, next) in zip(rows, rows.dropFirst()) where row.count == 1 && next.count == 1 {
      let (one, other) = (text.cells[row[0]], text.cells[next[0]])
      guard abs(one.area.minX - other.area.minX) < 3, one.area.minY - other.area.maxY < one.height * 1.2 else {
        continue
      }
      beside[row[0], default: []].append(next[0])
      beside[next[0], default: []].append(row[0])
    }
    for _ in 0..<2 {
      for (cell, others) in beside {
        guard let index = alone[cell], all[index].weight < [Reason].enough else { continue }
        let sure = others.count { other in
          alone[other].map { all[$0].weight >= [Reason].enough && all[$0].name.isWhole } == true
        }
        // Under one name the next line can say what they do, and between two of them it is somebody.
        guard sure > 0, isShapedLikeName(all[index], isKnown: !isLine.contains(cell) && sure < 2) else { continue }
        addAlike(&all[index])
      }
    }
  }
}
