import CoreGraphics
import Foundation

/// Which words of a page say what others are: *Tenant* before a name, over it, over its column or under the line that was
/// signed.
struct LabelsOnPage: Sendable {
  enum Place: Sendable { case inLine, beside, over, column, under }

  struct Asking: Sendable {
    let answer: AskedFor.Answer
    let isNumbered: Bool
    let place: Place
    /// Of an answer in several lines, one that isn't the first.
    var isLater = false
    /// Where it stands.
    var tokens = 0..<0
  }

  let text: PageText
  /// Passage by passage, in their order.
  private(set) var labels: [[AskedFor.Label]] = []
  /// What is asked for in the cells that have nothing but an answer, cell by cell.
  private var asked: [[Asking]]
  /// Cells that say what others are.
  private(set) var isLabel: [Bool]

  init(_ text: PageText, _ words: WordSense) {
    self.text = text
    labels = text.passages.map { AskedFor.labels(in: text.tokens[$0], isEnglish: words.language == .english) }
    asked = Array(repeating: [], count: text.cells.count)
    isLabel = text.cells.indices.map { _ in false }
    for index in text.cells.indices { isLabel[index] = isLabelCell(index) }
    for (cell, name) in text.asked {
      let tokens = name.split(whereSeparator: \.isWhitespace).map { Token(String($0), in: .zero, line: 0) }
      asked[cell] = AskedFor.labels(in: tokens[...]).map {
        Asking(answer: $0.answer, isNumbered: $0.isNumbered, place: .beside)
      }
    }
    guard isLabel.contains(true) else { return }
    let rows = PageText.rows(of: text.cells.map(\.area))
    let heads = Set(rows.indices.filter { isHead($0, in: rows) })
    askBeside(rows.indices.filter { !heads.contains($0) }.map { rows[$0] })
    askOverAndUnder(rows, except: Set(heads.flatMap { rows[$0] }))
    askInColumns(rows, heads)
    // What stands in several lines is one answer.
    for index in text.cells.indices.dropFirst() where text.cells[index].passage == text.cells[index - 1].passage {
      let isBroken = text.tokens[text.cells[index].tokens.lowerBound].gap == .broken
      guard asked[index].isEmpty || isBroken else { continue }
      asked[index] =
        (isBroken ? [] : asked[index])
        + asked[index - 1].filter { $0.place != .under }.map { one in
          var one = one
          one.isLater = one.isLater || !isBroken
          return one
        }
    }
  }

  func labels(in cell: Int) -> [AskedFor.Label] {
    let cell = text.cells[cell]
    let all = labels[cell.passage]
    let first = firstLabel(in: all) { $0.tokens.lowerBound >= cell.tokens.lowerBound }
    return Array(all[first...].prefix { $0.tokens.lowerBound < cell.tokens.upperBound })
  }

  /// The first one that something is true of, and of all behind it. A paragraph can have thousands of them, and each of its
  /// words asks.
  private func firstLabel(in all: [AskedFor.Label], _ isBehind: (AskedFor.Label) -> Bool) -> Int {
    var (low, high) = (0, all.count)
    while low < high {
      let middle = (low + high) / 2
      if isBehind(all[middle]) { high = middle } else { low = middle + 1 }
    }
    return low
  }

  /// Short, begins with what it asks for, and has no answer in it.
  private func isLabelCell(_ index: Int) -> Bool {
    let cell = text.cells[index]
    let end = cell.tokens.upperBound
    guard let first = labels(in: index).first,
      first.tokens.lowerBound - cell.tokens.lowerBound < 3 || cell.tokens.count < 7
    else { return false }
    // A line of a paragraph can begin with *Tenant* too.
    let isBroken = end < text.tokens.count && text.tokens[end].gap == .broken && cell.area.width > cell.height * 20
    guard text.tokens[cell.tokens.lowerBound].gap != .broken, !isBroken else { return false }
    // *City Water Dept* sends a bill, and asks nobody for their town.
    let isOffice =
      first.answer == .kind(.address) && cell.tokens.count > 1
      && text.tokens[cell.tokens].allSatisfy { $0.isLarge && $0.back == nil }
      && text.tokens[cell.tokens].contains(where: WordKinds.isOfCompany)
    if isOffice { return false }
    // *Name of the person. An entry is required.*
    if cell.tokens.count > 14 {
      return cell.tokens.count < 45 && first.tokens.lowerBound == cell.tokens.lowerBound
        && text.tokens[cell.tokens].contains { $0.back == "." }
    }
    // *Tenant: Miller* has its answer.
    guard !text.tokens[cell.tokens].dropLast().contains(where: { $0.back == ":" }) else { return false }
    // *(1)* and *4 Exemptions* are in labels, and more digits are an answer.
    let digits = cell.tokens.filter { index in
      let token = text.tokens[index]
      return token.hasDigit && !isInBrackets(token)
        && !(index == cell.tokens.lowerBound && (token.plain.count == 1 || token.back == "."))
    }
    guard digits.isEmpty else { return false }
    // Many forms say it in two languages: *Surname / Nom*.
    let part = cell.tokens.prefix { !["/", "–", "—", "-", "|"].contains(text.tokens[$0].text) }
    let own = labels(in: index).filter { part.contains($0.tokens.lowerBound) }
    guard let last = own.last else { return true }
    let others = part.filter { index in
      let token = text.tokens[index]
      return token.isLarge && !isInBrackets(token) && !own.contains { $0.tokens.contains(index) }
    }
    return others.isEmpty || others.count == 1 && others[0] < last.tokens.lowerBound
  }

  private func isInBrackets(_ token: Token) -> Bool { token.front == "(" || token.back == ")" }

  /// Those that have their answer beside them, and don't ask for another one under them.
  private var areAnswered: Set<Int> = []

  private mutating func ask(_ cell: Int, by label: Int, _ place: Place) {
    guard !isLabel[cell] || text.tokens[text.cells[cell].tokens].contains(where: \.hasDigit) else { return }
    // Far away on the same line is the next blank of the form, and not the answer.
    if place == .beside, text.cells[cell].area.minX - text.cells[label].area.maxX < 120 { areAnswered.insert(label) }
    // The head of a column can have two lines: *Sort code* over *and account*.
    var lines = [label]
    while place == .column, let next = lines.last.map({ $0 + 1 }), next < text.cells.count,
      text.tokens[text.cells[next].tokens.lowerBound].gap == .broken
    {
      lines.append(next)
    }
    let all = lines.flatMap { labels(in: $0) }
    let answers = place == .under ? all.filter { [.kind(.name), .somebody, .anybody].contains($0.answer) } : all
    asked[cell] += answers.map {
      Asking(answer: $0.answer, isNumbered: $0.isNumbered, place: place, tokens: $0.tokens)
    }
  }

  private mutating func askBeside(_ rows: [[Int]]) {
    for row in rows {
      for (label, answer) in zip(row, row.dropFirst()) where isLabel[label] {
        let gap = text.cells[answer].area.minX - text.cells[label].area.maxX
        if gap > -2, gap < 320 { ask(answer, by: label, .beside) }
      }
    }
  }

  private mutating func askOverAndUnder(_ rows: [[Int]], except heads: Set<Int>) {
    let order = rows.joined().map { $0 }
    for (place, index) in order.enumerated() where isLabel[index] {
      let label = text.cells[index]
      var answer: CGRect?
      for other in order[(place + 1)...] {
        let area = text.cells[other].area
        // The answer is right under it, and what comes below that is something else.
        if let answer, answer.midY - area.midY > area.height * 0.5 { break }
        if label.area.minY - area.maxY > max(label.height * 1.6, 18) { break }
        if text.cells[other].passage == label.passage,
          !text.tokens[text.cells[other].tokens].contains(where: { $0.isLarge || $0.hasDigit })
        {
          continue
        }
        if !areAnswered.contains(index), label.area.minY - area.maxY > -4, isUnder(area, label.area),
          !asked[other].contains(where: { $0.place == .beside })
        {
          ask(other, by: index, heads.contains(index) ? .column : .over)
          answer = area
        }
      }
      // The name over the line to sign on, which says what it is under it.
      for other in order[..<place].reversed() {
        let area = text.cells[other].area
        if area.minY - label.area.maxY > label.height * 1.2 { break }
        if area.minY - label.area.maxY > -label.height * 0.6, isUnder(area, label.area), !isLabel[other],
          asked[other].isEmpty
        {
          ask(other, by: index, .under)
        }
      }
    }
  }

  private func isUnder(_ area: CGRect, _ label: CGRect) -> Bool {
    abs(area.minX - label.minX) < 8 || area.minX > label.minX - 4 && area.minX < label.maxX
      || abs(area.midX - label.midX) < 4
  }

  /// A row with labels and no answers is the head of a table.
  private func isNumber(_ cell: Int) -> Bool {
    text.tokens[text.cells[cell].tokens].allSatisfy { $0.hasDigit && !$0.hasLetter }
  }

  private func isHead(_ number: Int, in rows: [[Int]]) -> Bool {
    let row = rows[number]
    let count = row.count { isLabel[$0] }
    // *Member no.*, *Visits*, *Paid*: one is enough if the next rows have an answer under each.
    let isOverTable =
      count > 0 && row.count > 1 && number + 2 < rows.count
      && rows[number + 1...number + 2].allSatisfy { next in
        next.count == row.count && !next.contains { isLabel[$0] }
          && zip(next, row).allSatisfy { isUnderHead(text.cells[$0].area, text.cells[$1].area) }
          // With two columns it can be a form. There numbers don't stand under each other.
          && (row.count > 2 || next.dropFirst().allSatisfy { isNumber($0) })
      }
    return (count > 1 && count * 2 >= row.count || isOverTable)
      && row.allSatisfy { cell in
        let tokens = text.tokens[text.cells[cell].tokens]
        return tokens.count < 7 && !tokens.contains(where: \.hasDigit)
      }
  }

  /// Each cell of the head says what stands in its column, as far as the table goes.
  private mutating func askInColumns(_ rows: [[Int]], _ heads: Set<Int>) {
    var head: [Int] = []
    var last: CGRect = .null
    var pitch: CGFloat = 0
    for (number, row) in rows.enumerated() {
      let area = row.reduce(CGRect.null) { $0.union(text.cells[$1].area) }
      if heads.contains(number) {
        (head, last, pitch) = (row, area, 0)
        continue
      }
      guard !head.isEmpty else { continue }
      let step = last.minY - area.maxY
      // Something else begins further down, or where a line goes on over the columns.
      let isText =
        row.count == 1 && head.count > 1 && area.maxX > text.cells[head[1]].area.minX && area.width > area.height * 18
      if isText || step > max(area.height * 2.2, pitch * 1.5 + area.height * 0.7) {
        head = []
        continue
      }
      pitch = max(pitch, step)
      last = area
      for cell in row {
        guard let column = head.first(where: { isUnderHead(text.cells[cell].area, text.cells[$0].area) }),
          isLabel[column],
          !asked[cell].contains(where: { $0.place == .over || $0.place == .column })
        else { continue }
        ask(cell, by: column, .column)
      }
    }
  }

  /// Both begin, end or have their middle at the same place.
  private func isUnderHead(_ area: CGRect, _ head: CGRect) -> Bool {
    abs(area.minX - head.minX) < 8 || abs(area.maxX - head.maxX) < 6 || abs(area.midX - head.midX) < 6
  }

  // MARK: Asking

  /// What is asked for where something begins: right before it, or by the cell that it is the answer in.
  ///
  /// - Parameter reach: How many words may stand between.
  func asking(at index: Int, reach: Int) -> [Asking] {
    let cell = text.cells[text.cellOfToken[index]]
    let all = labels[cell.passage]
    let behind = firstLabel(in: all) { $0.tokens.upperBound > index }
    let near = behind > 0 ? all[behind - 1] : nil
    let isAnswered = near.map { near in
      let label = text.cellOfToken[near.tokens.lowerBound]
      let here = text.cellOfToken[index]
      // *22 Quill Street* over a town has the word, and doesn't ask for anything.
      let isOther = text.tokens[text.cells[here].tokens.lowerBound].gap != .broken && !isLabel[label]
      return label != here && (areAnswered.contains(label) || isLabel[here] || isOther)
    }
    // What stands in brackets says nothing about what comes behind them: *(home mortgage interest), 1098-E*.
    if let near, isAnswered == false, index - near.tokens.upperBound < 40,
      isOutOfBrackets(near.tokens.lowerBound..<index)
    {
      return []
    }
    // *Invoice 20418* is an invoice, and *invoice for the account 20418* isn't.
    if let near, isAnswered == false,
      index - near.tokens.upperBound <= (near.answer.isNobodys ? isBehindTown(index) ? 1 : 0 : reach),
      !text.tokens[near.tokens.upperBound..<index].contains(where: { $0.hasDigit || $0.back == "." || $0.back == ";" })
    {
      return [Asking(answer: near.answer, isNumbered: near.isNumbered, place: .inLine, tokens: near.tokens)]
    }
    // *Description* says something about all of the cell, and nothing about a number in the middle of it.
    let isFirst = text.tokens[text.cells[text.cellOfToken[index]].tokens.lowerBound..<index].allSatisfy(\.plain.isEmpty)
    return asked[text.cellOfToken[index]].filter { isFirst || $0.answer != .nothing }
  }

  private func isOutOfBrackets(_ range: Range<Int>) -> Bool {
    var depth = 0
    for letter in text.tokens[range].lazy.map(\.text).joined() {
      if letter == "(" { depth += 1 }
      if letter == ")" { depth -= 1 }
      if depth < 0 { return true }
    }
    return false
  }

  /// *RCS Lyon 123 456 789*, *Amtsgericht Köln 12345*
  private func isBehindTown(_ index: Int) -> Bool {
    let before = text.tokens[max(index - 1, 0)]
    return before.isLarge && !before.isLoud && !before.hasDigit && !before.isEnd
  }

  /// Whether a cell is the answer to a label beside it, so that nothing goes on there from the line above.
  func isOwnAnswer(_ index: Int) -> Bool {
    let cell = text.cellOfToken[index]
    return text.cells[cell].tokens.lowerBound == index && asked[cell].contains { $0.place == .beside && !$0.isLater }
  }

  /// Whether a word is a part of a label.
  func isLabelled(_ index: Int) -> Bool {
    let all = labels[text.cells[text.cellOfToken[index]].passage]
    let next = firstLabel(in: all) { $0.tokens.upperBound > index }
    return next < all.count && all[next].tokens.contains(index)
  }

  /// Whether something begins here that asks for this.
  func asks(_ answer: AskedFor.Answer, at index: Int) -> Bool {
    let all = labels[text.cells[text.cellOfToken[index]].passage]
    let here = firstLabel(in: all) { $0.tokens.lowerBound >= index }
    return here < all.count && all[here].tokens.lowerBound == index && all[here].answer == answer
  }

  /// Whether the label right before a word is the first thing on its line, also on the line above.
  func beginsLine(before index: Int) -> Bool {
    let all = labels[text.cells[text.cellOfToken[index]].passage]
    let before = firstLabel(in: all) { $0.tokens.upperBound >= index }
    guard before < all.count, all[before].tokens.upperBound == index else { return false }
    let label = all[before]
    // *7. Maiden surname*
    let first = text.cells[text.cellOfToken[label.tokens.lowerBound]].tokens.lowerBound
    let isNumbered = label.tokens.lowerBound == first + 1 && text.tokens[first].isDigits
    let isAllOfCell = isLabel[text.cellOfToken[label.tokens.lowerBound]] && text.tokens[index].gap == .line
    return (label.tokens.lowerBound == first || isNumbered || isAllOfCell)
      && text.tokens[label.tokens.lowerBound].gap != .broken
  }
}
