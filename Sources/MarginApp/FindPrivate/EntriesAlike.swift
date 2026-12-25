import CoreGraphics
import Foundation

/// The entries of a list, which are all built alike: a name over a street and a phone number, *Family, Given* on each line,
/// or the names in a column of a table. What most of them are, the others are too, however rare the words are.
struct EntriesAlike {
  private let text: PageText
  /// Lines that say who an entry is about.
  private(set) var heads: Set<Int> = []
  /// Lines that say *Family, Given*.
  private(set) var turned: Set<Int> = []
  /// Lines with a street, a number or a mail address.
  private let isData: [Bool]

  /// - Parameters:
  ///   - isContact: Whether a word is a part of an address, a phone number or a mail address.
  ///   - isAnswer: Whether a line that begins with a word is the answer to a label beside it. A form is no list.
  init(_ text: PageText, _ words: WordSense, isContact: (Int) -> Bool, isAnswer: (Int) -> Bool) {
    self.text = text
    let cells = text.cells
    isData = cells.map { cell in
      cell.tokens.count < 9 && (text.tokens[cell.tokens.lowerBound].hasDigit || cell.tokens.contains(where: isContact))
    }
    let lines = cells.indices.filter {
      Self.canBeName(text.tokens[cells[$0].tokens], words) && !isAnswer(cells[$0].tokens.lowerBound)
    }
    // What somebody is called first, or words that no dictionary has.
    let known = Set(
      lines.filter { line in
        let tokens = text.tokens[cells[line].tokens]
        return tokens.contains { words.firstName($0) != nil }
          || words.isEnglish && tokens.count > 1 && tokens.allSatisfy(words.isUnknown)
      })
    let commas = Set(lines.filter { isTurned(cells[$0], words) })

    // Over a contact, or before one on the same line. A list of offices has no first names in it.
    let below = Self.linesBelow(cells)
    let entries = lines.filter { line in
      if let next = below[line], cells[next].tokens.contains(where: isContact) { return true }
      return cells[(line + 1)..<min(line + 6, cells.count)].contains { other in
        abs(other.area.midY - cells[line].area.midY) < other.height * 0.3 && other.tokens.count < 9
          && other.area.minX > cells[line].area.minX && other.tokens.contains(where: isContact)
      }
    }
    let sure = entries.count(where: known.contains)
    if entries.count > 2, sure > 1, sure * 4 >= entries.count { heads.formUnion(entries) }
    // With a comma they are people, also if hardly any of them is known.
    let turnedEntries = entries.filter(commas.contains)
    if turnedEntries.count > 2, turnedEntries.contains(where: known.contains) { turned.formUnion(turnedEntries) }
    for (_, column) in Dictionary(grouping: commas, by: { (cells[$0].area.minX / 4).rounded() }) {
      let sure = column.count(where: known.contains)
      if column.count > 2, sure > 1, sure * 4 >= column.count { turned.formUnion(column) }
    }
    heads.formUnion(turned)
  }

  /// *Miller, Anna*, but not *Springfield, Illinois*.
  private func isTurned(_ cell: PageText.Cell, _ words: WordSense) -> Bool {
    let inside = cell.tokens.dropLast().filter { text.tokens[$0].back == "," }
    guard inside.count == 1, let comma = inside.first else { return false }
    return !text.tokens[comma + 1..<cell.tokens.upperBound].contains {
      WordKinds.states.contains($0.plain) || AddressWords.stateNames.contains($0.small)
    }
  }

  /// A few words with capitals and nothing else, none of which stands on forms. *Alder Homes Ltd, Rosa* is a firm with
  /// somebody whose name goes on in the next line.
  private static func canBeName(_ tokens: ArraySlice<Token>, _ words: WordSense) -> Bool {
    guard (1...6).contains(tokens.count), tokens.last?.back != ":",
      !tokens.contains(where: { WordKinds.legalForms.contains($0.small) })
    else { return false }
    return tokens.allSatisfy { token in
      token.hasLetter && !token.hasDigit && token.mark == nil && token.back != ":"
        && (token.isLarge || WordKinds.particles.contains(token.small))
        && (!words.isLabel(token) || WordKinds.particles.contains(token.small) || token.isInitial)
    }
  }

  /// The line right under each, in its column.
  private static func linesBelow(_ cells: [PageText.Cell]) -> [Int: Int] {
    var below: [Int: Int] = [:]
    let columns = Dictionary(grouping: cells.indices) { (cells[$0].area.minX / 4).rounded() }
    for (_, column) in columns {
      let column = column.sorted { cells[$0].area.midY > cells[$1].area.midY }
      for (line, next) in zip(column, column.dropFirst()) {
        let gap = cells[line].area.minY - cells[next].area.maxY
        if gap > -cells[line].height * 0.5, gap < cells[line].height { below[line] = next }
      }
    }
    return below
  }

  /// Whether some words begin a line that says who an entry is about.
  func isHead(_ start: Int) -> Bool {
    let cell = text.cellOfToken[start]
    return heads.contains(cell) && text.cells[cell].tokens.lowerBound == start
  }
  func isTurned(_ start: Int) -> Bool { turned.contains(text.cellOfToken[start]) && isHead(start) }

  /// Those of some words that stand in a column in which most are sure.
  ///
  /// - Parameter found: Words that may be somebody, and how much says so by itself.
  func inColumns(_ found: [(tokens: Range<Int>, weight: Int)]) -> Set<Int> {
    var alike: Set<Int> = []
    // Lines of a paragraph begin at the same place as well, and are no entries.
    let entries = found.filter { one in
      let cell = text.cells[text.cellOfToken[one.tokens.lowerBound]].tokens
      let last = text.tokens[one.tokens.upperBound - 1]
      if last.back == ":" { return true }
      // *Open Items as of June* is a heading.
      return cell.count < 7
        && (one.tokens.upperBound >= cell.upperBound || last.isEnd || text.tokens[one.tokens.upperBound].front != nil)
    }
    guard entries.count > 2 else { return [] }
    let columns = Dictionary(grouping: entries) { (text.tokens[$0.tokens.lowerBound].area.minX / 3).rounded() }
    for (_, entries) in columns {
      // Each on a line of its own.
      let lines = Set(entries.map { text.tokens[$0.tokens.lowerBound].area.midY.rounded() })
      guard lines.count > 2, lines.count == entries.count else { continue }
      // *Anna: …*, *Peter: …*, *Anna: …* is a talk.
      let speakers = entries.filter { text.tokens[$0.tokens.upperBound - 1].back == ":" }.map { text.said($0.tokens) }
      if speakers.count == entries.count, Set(speakers).count < speakers.count {
        alike.formUnion(entries.map(\.tokens.lowerBound))
        continue
      }
      // A few names among other things at the same place aren't a list of names. Streets and numbers belong to them.
      let area = entries.reduce(CGRect.null) { $0.union(text.tokens[$1.tokens.lowerBound].area) }
      let others = text.cells.indices.count { index in
        let first = text.tokens[text.cells[index].tokens.lowerBound]
        return !isData[index] && abs(first.area.minX - area.minX) < 3 && first.area.midY > area.minY
          && first.area.midY < area.maxY
          && !entries.contains { text.cells[index].tokens.contains($0.tokens.lowerBound) }
      }
      guard others * 3 < entries.count else { continue }
      // Where nothing else stands in the column, half a reason for each of them is enough: a rota of first names.
      let isRota =
        others == 0 && Set(entries.map { text.said($0.tokens) }).count > 3
        && entries.allSatisfy {
          text.cells[text.cellOfToken[$0.tokens.lowerBound]].tokens.lowerBound == $0.tokens.lowerBound
        }
      let sure = entries.count { $0.weight >= (isRota ? Reason.Weight.fair.rawValue : [Reason].enough) }
      guard sure > 1, sure * 2 >= entries.count else { continue }
      alike.formUnion(entries.map(\.tokens.lowerBound))
    }
    return alike
  }
}
