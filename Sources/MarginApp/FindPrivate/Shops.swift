import CoreGraphics

/// Where somebody has paid, in the rows of a statement: *Netflix.com*, *Kroger #0412*, *Shell Oil 57442*, *Columbia Gas*. No
/// word says there that it is a company, but the row does.
struct Shops {
  let text: PageText
  let labels: LabelsOnPage
  let words: WordSense
  /// Words that are a part of something else: a date, somebody, a number.
  let isTaken: (Int) -> Bool

  /// - Parameter amounts: Words that say how much it was. There is a shop only beside one.
  func places(besides amounts: Set<Int>) -> [Range<Int>] {
    guard !amounts.isEmpty else { return [] }
    let rows = PageText.rows(of: text.cells.map(\.area))
    return rows.filter { row in row.contains { text.cells[$0].tokens.contains(where: amounts.contains) } }
      .flatMap { row in row.flatMap { cell in parts(of: text.cells[cell].tokens) } }.filter(isShop)
      .sorted { $0.lowerBound < $1.lowerBound }
  }

  /// What stands between the date and the amount, if all of the row is in one cell.
  private func parts(of cell: Range<Int>) -> [Range<Int>] {
    var (parts, start): ([Range<Int>], Int) = ([], cell.lowerBound)
    for index in cell where isTaken(index) {
      if index > start { parts.append(start..<index) }
      start = index + 1
    }
    return start < cell.upperBound ? parts + [start..<cell.upperBound] : parts
  }

  private func isShop(_ tokens: Range<Int>) -> Bool {
    let all = text.tokens[tokens]
    guard (1...4).contains(tokens.count), let last = all.last, all.allSatisfy({ $0.mark == nil }) else { return false }
    if tokens.count == 1 { return last.isWeb }
    let hasNumber = last.isDigits && (last.text.hasPrefix("#") || (3...6).contains(last.plain.count))
    let name = hasNumber ? all.dropLast() : all
    let isFirm = name.last.map(WordKinds.isOfCompany) == true
    // *Check 1041*, *Transfer 4412*, *Invoice 20418* and *Rosa Baker* are something else.
    let isName = name.allSatisfy { token in
      token.isLarge && !token.hasDigit && token.back == nil && (isFirm || !words.isLabel(token))
        && !WordKinds.beforeTo.contains(token.small) && words.firstName(token) != .name
    }
    return isName && (isFirm || hasNumber && !tokens.contains(where: labels.isLabelled))
  }
}
