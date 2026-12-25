import CoreGraphics
import Foundation

// How likely each blank is one. Its shape was judged when it was found. Here the words beside it, the others like it
// and the rest of the page have their say.
extension BlankFinder {
  /// Returns how likely it is that anyone should write on this page at all.
  mutating func weighEverything() throws -> Double {
    let askings = candidates.map { $0.label.map { judge($0.ending ?? $0.text) } }
    let reserved = reservedAreas()
    let ticks = candidates.filter { $0.kind == .tick && !$0.isInGrid }.map(\.rect)
    for index in candidates.indices {
      try watch.check()
      weigh(&candidates[index], askings[index], ticks: ticks)
      if reserved.contains(where: { $0.contains(candidates[index].rect.middle) }) {
        candidates[index].sureness.add("in a part that someone else fills in", -5)
      }
    }
    try weighSigning()
    weighRows()
    weighListsOfNames()
    for index in candidates.indices where standsBesidePoint(index) {
      candidates[index].sureness.add("a box beside each of several points", 1.6)
    }
    let support = supports(askings)
    for index in candidates.indices where dividesPage(index, askings) {
      candidates[index].sureness.add("one of several rules with headings below", -2)
    }
    for index in candidates.indices { candidates[index].sureness.add("others like it that ask", support[index]) }
    let short = candidates.indices.filter { candidates[$0].origin == .line && candidates[$0].rect.width < 110 }
    for index in short where areCounted(index, among: short) {
      candidates[index].sureness.add("one of a column of short lines", 1)
    }

    // Blanks come in company. Alone on a page that otherwise asks for nothing, even a good line is more likely
    // something else, and between ten sure ones a doubtful one is more likely real. But a contract asks for nothing and
    // still has to be signed, so the page says less against a line the more its own surroundings speak of signing.
    let strength = strength()
    let mood = max(-1.3, min(1.2, -1.3 + 1.15 * log2(1 + strength)))
    for index in candidates.indices {
      let own = mood < 0 ? 1 - min(1, max(0, (candidates[index].signing - 0.7) / 1.2)) : 1
      switch candidates[index].origin {
      case .field: break
      case .squares: candidates[index].sureness.add("the rest of the page", mood * 0.5)
      default: candidates[index].sureness.add("the rest of the page", mood * own)
      }
      if let most = candidates[index].ceiling {
        candidates[index].sureness.limit("no word near it speaks of signing", to: most)
      }
      // A field and the print saying the same is as good as it gets.
      if candidates[index].evidence == .printedAndField { candidates[index].sureness.raise("a form field", to: 2) }
    }
    return 1 / (1 + exp(2.2 - 2.2 * log2(1 + strength)))
  }

  /// How much on this page asks for an answer, counted in sure blanks.
  private func strength() -> Double {
    var sum = 0.0
    var ticks = 0.0
    var tables: [Int: Double] = [:]
    // Places that only might be there to be signed say nothing about the rest of the page.
    for candidate in candidates where !(candidate.isSigned && candidate.ceiling != nil) {
      var share = min(1, max(0, candidate.sureness.sum) / 2)
      // Words that only name something could as well stand beside an answer.
      let isPlain = candidate.label.map { !judge($0.text).isClear } ?? true
      if [.cell, .room, .box].contains(candidate.origin), isPlain { share *= 0.4 }
      if candidate.origin == .tick {
        ticks += share * 0.5
      } else if let table = candidate.table {
        tables[table, default: 0] += share
      } else {
        sum += share
      }
    }
    // Forty empty cells are still only one table, and a list to tick off is still only one list.
    return sum + min(2.5, ticks) + tables.values.reduce(0) { $0 + min(1.5, $1) }
  }

  /// The frames that say they are for the office, with everything in them.
  private func reservedAreas() -> [CGRect] {
    phrases.filter { Self.isReserved($0.text) }.flatMap { phrase -> [CGRect] in
      let frames = (closedBoxes.touching(phrase.rect) + fillBands.touching(phrase.rect)).filter {
        $0.insetBy(dx: -2, dy: -2).contains(phrase.rect) && $0.area < page.area * 0.6
      }
      guard let own = frames.min(by: { $0.area < $1.area }) else { return [] }
      guard own.height < phrase.rect.height * 2.6 else { return [own] }
      // Only a band with the heading. What it speaks of comes right below.
      let below = closedBoxes.touching(CGRect(x: own.midX, y: own.minY - 4, width: 1, height: 3)).filter {
        $0.maxY <= own.minY + 1.5 && abs($0.width - own.width) < 6
      }
      let around = frames.filter { $0.area > own.area * 1.5 }.min { $0.area < $1.area }
      return [own] + (below.isEmpty ? around.map { [$0] } ?? [] : below)
    }
  }

  // MARK: - The words beside it

  private func weigh(_ candidate: inout Candidate, _ asking: Asking?, ticks: [CGRect]) {
    let ask = asking?.weight ?? 0
    if let label = candidate.label, Self.isReserved(label.text) {
      candidate.sureness.add("someone else fills this in", -5)
    }
    switch candidate.origin {
    case .line, .underscores, .dots:
      if let label = candidate.label { weighLine(&candidate, label, ask) } else { weighNamelessLine(&candidate) }
    case .squares:
      if candidate.label != nil {
        candidate.sureness.add("has a name", 0.5 + max(-0.6, ask * 0.2))
      } else {
        candidate.sureness.add("nothing names it", candidate.purpose == nil ? -1 : 0)
      }
    case .tick:
      weighTick(&candidate, among: ticks)
    case .box:
      if let label = candidate.label {
        let gap = label.side == .left ? candidate.rect.minX - label.rect.maxX : label.rect.minY - candidate.rect.maxY
        switch label.side {
        case .left: candidate.sureness.add("words in front of it", gap < 20 ? 0.5 : gap < 60 ? 0.2 : -0.3)
        case .below: candidate.sureness.add("words below it, like a caption", ask >= 1.3 ? -0.4 : -1.2)
        default: candidate.sureness.add("words above it", 0.3)
        }
        candidate.sureness.add("what its words ask for", ask)
      } else {
        candidate.sureness.add("nothing names it", -1.3)
        weighSurroundings(&candidate)
      }
    case .cell, .room:
      if candidate.label == nil {
        candidate.sureness.add("nothing names it", candidate.hasUnreadLabel ? 0.4 : -0.5)
      } else if let label = candidate.label, label.side != .inside, candidate.origin == .cell,
        candidate.sureness.reasons.allSatisfy({ $0.reason != "what its words ask for" })
      {
        candidate.sureness.add("what its words ask for", ask * 0.8)
      }
    case .field:
      if candidate.label != nil { candidate.sureness.add("has a name", 0.4) }
    }
  }

  private func weighLine(_ candidate: inout Candidate, _ label: Label, _ ask: Double) {
    let isWide = isWide(candidate)
    var ask = ask
    if candidate.isNamedLikeAnother {
      candidate.sureness.add("its words name another blank", -0.4)
      ask = min(0, ask)
    }
    switch label.side {
    case .left, .inside:
      // All answers in a column of rows begin at the same place, however short their names are.
      let gap = candidate.row == nil ? candidate.rect.minX - label.rect.maxX : 24
      let isLevel = (-1.6...5).contains(label.baseline - candidate.lines[0].y) || isScan
      let isLed = gap >= 24 && dotsLead(from: label.rect, to: candidate.rect, line: label.baseline)
      candidate.sureness.add(
        "words in front of it",
        gap < 8 && isLevel ? 1.6 : gap < 24 ? (isLevel ? 1.1 : 0.4) : isLed ? 1.1 : gap < 70 ? 0.4 : -0.3)
      // `I, ____, live at ____`: right in front of a gap in a sentence, any words will do.
      let isInline = gap < 8 && label.text.last?.isPunctuation != true
      let isOnlyNamed = candidate.row != nil && !Asking.isNothingElse(label.text)
      let ask = isOnlyNamed ? min(0.4, ask) : max(ask, Asking.inFront(of: label.text))
      candidate.sureness.add(
        "what its words ask for", isInline && ask > -1 ? max(candidate.isTyped ? 0.5 : 0.1, ask) : ask)
      // A heading that is underlined all the way across is still a heading.
      if gap < 5, candidate.row == nil, candidate.lines[0].lo > label.rect.maxX, levelRuns(under: label, candidate),
        !label.text.hasSuffix(":"), candidate.rect.maxX - label.rect.minX > contentWidth * 0.8
      {
        candidate.sureness.add("rule under a heading", ask >= 1.3 ? -1 : -2.5)
      }
      if candidate.row == nil, ask < 0.8, !label.text.hasSuffix(":"), levelRuns(under: label, candidate) {
        candidate.sureness.add("the line runs below the words too, as below an answer", -1)
      }
    case .right:
      let isBracketed = label.rect.width > 0 && !label.text.contains("(") && ask >= 0
      candidate.sureness.add("words behind it", isBracketed ? 0.5 : 0.3)
      let first = Asking.plain(label.text).split(separator: " ").first.map(String.init) ?? ""
      if Self.promises.contains(first), candidate.rect.width < 110 {
        candidate.sureness.add("a promise to put initials to", 1.2)
      } else if candidate.rect.width < 70 {
        candidate.sureness.add("a short line in front of words", 0.8)
      } else {
        candidate.sureness.add("what its words ask for", ask)
      }
    case .below:
      let isMatched =
        abs(label.rect.minX - candidate.rect.minX) < 8 || abs(label.rect.midX - candidate.rect.midX) < 8
      candidate.sureness.add("words below it", isMatched ? 0.6 : 0.2)
      candidate.sureness.add("what its words ask for", ask)
      if label.size > textSize * 1.08 { candidate.sureness.add("words in large print", -0.8) }
      if label.text.hasSuffix(":") { candidate.sureness.add("words that speak of what comes below them", -2) }
      if isWide { candidate.sureness.add("as wide as the page", ask >= 1.3 ? -0.5 : -1) }
      if isWide, isAtFoot(candidate, label) { candidate.sureness.add("at the foot of the page", -1.5) }
    case .above:
      candidate.sureness.add("words above it", 0.2)
      candidate.sureness.add("what its words ask for", ask)
      if label.size > textSize * 1.25 { candidate.sureness.add("words in large print", -1.2) }
      let isNumbered = ask >= 0 && isInNumberedForm(label.rect)
      if isNumbered { candidate.sureness.add("the question of a numbered form", 1) }
      if isWide, candidate.lines.count < 3 {
        candidate.sureness.add("as wide as the page", ask >= 1.3 || isNumbered ? -0.3 : -1)
      }
    }
  }

  /// `I have read the rules`, `We agree`, in some languages.
  private static let promises: Set<String> = ["i", "we", "my", "ich", "wir", "je", "nous", "yo", "io", "eu", "ik"]

  private func weighNamelessLine(_ candidate: inout Candidate) {
    if candidate.isTyped {
      // Underscores that nothing names are there to divide the page.
      candidate.sureness.add("nothing names it", isWide(candidate) ? -2 : -1.2)
    } else {
      candidate.sureness.add("nothing names it", candidate.lines.count >= 3 ? -0.5 : -1)
      // The upper ends of letters that couldn't be read look like a short line.
      if isScan, candidate.rect.width < 30 { candidate.sureness.add("short, on a scan", -1) }
    }
    // `____, born on ____`: the sentence begins with the blank.
    if candidate.rect.width > 40, let line = candidate.lines.first,
      phraseBands.touching(CGRect(x: line.hi, y: line.y, width: 8, height: 6)).contains(where: {
        $0.rect.minX > line.hi - 2 && abs($0.baseline - line.y) < 3
          && ($0.text.first?.isLowercase == true || $0.text.first == ",")
      })
    {
      candidate.sureness.add("a sentence goes on behind it", 2.2)
    }
    weighSurroundings(&candidate)
  }

  /// `____ kg` or `€ ____`.
  func hasUnit(beside candidate: Candidate) -> Bool {
    guard let line = candidate.lines.first else { return false }
    let y = candidate.isRuled ? line.y : candidate.rect.midY - textSize * 0.3
    let places = [candidate.rect.maxX, candidate.rect.minX - 16].map { CGRect(x: $0, y: y, width: 16, height: 4) }
    return places.contains { place in
      wordBands.touching(place).contains {
        abs($0.baseline - y) < 5 && Self.isUnit($0.text)
          && ($0.rect.minX >= candidate.rect.maxX - 2 || $0.rect.maxX <= candidate.rect.minX + 2)
      }
    }
  }

  private func weighSurroundings(_ candidate: inout Candidate) {
    if hasUnit(beside: candidate) { candidate.sureness.add("a unit or a currency beside it", 1.6) }
    if isScan, candidate.isRuled, hasUnreadWords(beside: candidate) {
      candidate.sureness.add("words beside it nobody could read", 2)
    }
  }

  private func weighTick(_ candidate: inout Candidate, among ticks: [CGRect]) {
    let rect = candidate.rect
    let alike = ticks.filter { other in
      abs(other.width - rect.width) < 1 && abs(other.height - rect.height) < 1 && other != rect
    }
    // Boxes to tick stand in rows or columns. Squares on a plan and circles around a table don't.
    func isInLine(_ other: CGRect) -> Bool {
      abs(other.midX - rect.midX) < 2.5 || abs(other.midY - rect.midY) < 2.5
    }
    func distance(_ other: CGRect) -> CGFloat { hypot(other.midX - rect.midX, other.midY - rect.midY) }
    let nearest = alike.min { distance($0) < distance($1) }
    let inLine = alike.count(where: isInLine)
    if let label = candidate.label {
      let gap: CGFloat
      switch label.side {
      case .right: gap = label.rect.minX - rect.maxX
      case .left: gap = rect.minX - label.rect.maxX
      default: gap = 6
      }
      let isLed = label.side == .left && dotsLead(from: label.rect, to: rect, line: label.baseline)
      candidate.sureness.add(
        "words beside it", gap < 16 ? (label.side == .right ? 1.1 : 0.8) : isLed ? 1.1 : gap < 60 ? 0.5 : 0.1)
      if isLed {
        // At the end of its own question it stands where that ends, whatever other boxes there are.
      } else if let nearest, !isInLine(nearest) {
        candidate.sureness.add("others around it, but not in line", -2)
      } else {
        candidate.sureness.add("others in line with it", inLine >= 3 ? 1 : inLine >= 1 ? 0.6 : -0.8)
      }
      if inLine < 2, label.text.allSatisfy({ $0.isNumber || ".)".contains($0) }) {
        candidate.sureness.add("only a number beside it", -1.5)
      }
    } else {
      candidate.sureness.add("nothing names it", -1.4)
    }
    if drawings.touching(rect.insetBy(dx: -8, dy: -8)).contains(where: { $0.width > 40 && $0.height > 40 }) {
      candidate.sureness.add("part of a picture", -1)
    }
  }

  /// A rule across the page near its end, or with more than one thing below it, such as a page number.
  private func isAtFoot(_ candidate: Candidate, _ label: Label) -> Bool {
    let row = CGRect(x: candidate.rect.minX, y: label.rect.midY - 1, width: candidate.rect.width, height: 2)
    return !(page.height * 0.14...page.height * 0.9).contains(candidate.lines[0].y)
      || phraseBands.touching(row).count > 1
  }

  // MARK: - Others like it

  /// Someone's name under each of many lines of the same length: who is who, and nothing to write on any of them. Some
  /// of the names may not have been read well.
  private mutating func weighListsOfNames() {
    let lines = candidates.indices.filter { candidates[$0].origin == .line && candidates[$0].label?.side == .below }
    for alike in Dictionary(grouping: lines, by: { Int((candidates[$0].rect.width / 4).rounded()) }).values
    where alike.count > 8 {
      let names = alike.count { candidates[$0].label.map { Signatory.isPerson($0.text) } ?? false }
      guard names * 2 > alike.count else { continue }
      for index in alike { candidates[index].sureness.add("in a list of names", -4) }
    }
  }

  /// `Name`, `Street` and `Voice`, each at the start of a row with a line below it: two that can only be questions speak
  /// for the third. Where none of several is one, it is a list of shops or of people who are coming.
  private mutating func weighRows() {
    let rows = candidates.indices.filter { candidates[$0].row != nil }
    let alike = Dictionary(grouping: rows) { index in
      candidates[index].row.map { [Int($0.minX / 3), Int($0.maxX / 3)] } ?? []
    }
    for rows in alike.values {
      let asking = rows.count { candidates[$0].label.map { Asking.isNothingElse($0.text) } ?? false }
      for index in rows {
        if asking >= 2, asking * 3 >= rows.count {
          candidates[index].sureness.add("in rows that ask", 1.2)
        } else if asking == 0, rows.count >= 3 {
          candidates[index].sureness.add("in a list that asks for nothing", -1)
        }
      }
    }
  }

  /// Small empty boxes or short lines of one size below each other, each with a sentence beside it: for initials.
  private func standsBesidePoint(_ index: Int) -> Bool {
    func isBesideWords(_ candidate: Candidate) -> Bool {
      let rect = candidate.rect
      let row = CGRect(x: rect.minX - 460, y: rect.minY, width: rect.width + 490, height: min(14, rect.height))
      return phraseBands.touching(candidate.isRuled ? row : row.union(rect)).contains {
        ($0.rect.maxX < rect.minX || $0.rect.minX > rect.maxX) && $0.words.count > 3 && !$0.text.hasSuffix(":")
      }
    }
    let (own, rect) = (candidates[index], candidates[index].rect)
    guard own.origin == .box || own.origin == .line && own.lines.count == 1, (24...110).contains(rect.width),
      own.isRuled || (14...60).contains(rect.height), isBesideWords(own)
    else { return false }
    let alike = candidates.filter {
      $0.origin == own.origin && abs($0.rect.minX - rect.minX) < 2 && abs($0.rect.width - rect.width) < 2
        && (own.isRuled || abs($0.rect.height - rect.height) < 2)
    }
    return alike.count > 2 && alike.allSatisfy(isBesideWords)
  }

  /// `How many` over a column of short lines of the same length, each in a row of its own with words at its start.
  private func areCounted(_ index: Int, among short: [Int]) -> Bool {
    let rect = candidates[index].rect
    let alike = short.filter {
      abs(candidates[$0].rect.minX - rect.minX) < 1.5 && abs(candidates[$0].rect.width - rect.width) < 1.5
    }
    return alike.count >= 3
      && alike.allSatisfy { other in
        let line = candidates[other].lines[0]
        return phraseBands.touching(CGRect(x: rect.minX - 420, y: line.y, width: 415, height: 8)).contains {
          abs($0.baseline - line.y) < 8 && $0.rect.maxX < rect.minX && $0.text.contains(where: \.isLetter)
        }
      }
  }

  /// `Step 1: Who you are`, `Step 4: Sign here`: rules from edge to edge with a heading below each. One of them may
  /// sound like a question, but together they only divide the page.
  private func dividesPage(_ index: Int, _ askings: [Asking?]) -> Bool {
    let candidate = candidates[index]
    guard candidate.origin == .line, candidate.label?.side == .below, isWide(candidate) else { return false }
    let others = candidates.indices.filter { other in
      other != index && candidates[other].origin == .line && candidates[other].label?.side == .below
        && abs(candidates[other].rect.minX - candidate.rect.minX) < 3
        && abs(candidates[other].rect.maxX - candidate.rect.maxX) < 3
    }
    return others.count { askings[$0]?.isClear != true } * 2 > others.count
  }

  /// Blanks that look the same and have their names in the same place hold each other up, as long as some of those
  /// names really ask for something.
  private func supports(_ askings: [Asking?]) -> [Double] {
    struct Look: Hashable {
      var origin: Candidate.Origin
      var side: Blank.Side?
      var thickness: Int
    }
    func look(_ candidate: Candidate, named: Bool) -> Look {
      Look(
        origin: candidate.origin, side: named ? candidate.label?.side : nil,
        thickness: isScan ? 0 : Int((candidate.thickness * 5).rounded()))
    }
    func gap(_ candidate: Candidate) -> CGFloat {
      guard let label = candidate.label, let line = candidate.lines.first else { return 0 }
      return label.side == .left ? 0 : label.rect.minY - line.y
    }
    /// Words right in front of a line are nearly as telling as words that ask.
    func worth(_ index: Int) -> Double {
      guard let asking = askings[index], let label = candidates[index].label, candidates[index].sureness.sum > -1 else {
        return 0
      }
      if asking.isClear { return 0.35 }
      let isTight =
        label.side == .left && candidates[index].rect.minX - label.rect.maxX < 8 && candidates[index].isRuled
        && candidates[index].row == nil && !levelRuns(under: label, candidates[index])
      return isTight && asking.weight >= 0 ? 0.25 : 0
    }
    var asking: [Look: [(index: Int, gap: CGFloat, worth: Double)]] = [:]
    for (index, candidate) in candidates.enumerated() {
      let worth = worth(index)
      guard worth > 0 else { continue }
      asking[look(candidate, named: true), default: []].append((index, gap(candidate), worth))
      asking[look(candidate, named: false), default: []].append((index, 0, worth))
    }
    return candidates.indices.map { index in
      let candidate = candidates[index]
      guard [.line, .underscores, .dots, .box, .room].contains(candidate.origin) else { return 0 }
      let isNamed = candidate.label != nil
      let own = gap(candidate)
      let others = (asking[look(candidate, named: isNamed)] ?? []).reduce(0.0) { sum, other in
        other.index != index && (!isNamed || abs(other.gap - own) < 3) ? sum + other.worth : sum
      }
      return min(1.05, others) * (isNamed ? 1 : 0.6)
    }
  }
}
