import CoreGraphics
import Foundation

// Finding the words that name each blank.
extension BlankFinder {
  private struct Option {
    var label: Label
    var score: CGFloat
    /// Tells phrases apart by where they start.
    var phrase: [CGFloat]
    var isRunning = false
    /// Starts with the number of a question, so it begins something instead of closing it.
    var isNumbered = false
  }

  mutating func removeRepeats() {
    var kept: [Candidate] = []
    let order = candidates.indices.sorted {
      (candidates[$0].sureness.sum, -$0) > (candidates[$1].sureness.sum, -$1)
    }
    var places: [Int: [CGRect]] = [:]
    for index in order {
      let candidate = candidates[index]
      let rows = Int(candidate.rect.minY / 40)...max(Int(candidate.rect.minY / 40), Int(candidate.rect.maxY / 40))
      let isRepeat = rows.contains { row in
        (places[row] ?? []).contains { other in
          other.overlap(with: candidate.rect) > 0.6 * min(other.area, candidate.rect.area)
        }
      }
      if isRepeat { continue }
      kept.append(candidate)
      for row in rows { places[row, default: []].append(candidate.rect) }
    }
    candidates = kept
  }

  mutating func nameEverything() throws {
    let blanks = Bands(candidates.map(\.rect)) { $0 }
    var options: [[Option]] = []
    for candidate in candidates {
      try watch.check()
      if candidate.label != nil {
        options.append([])
      } else if candidate.kind == .tick {
        options.append(tickOptions(candidate.rect))
      } else {
        options.append(lineOptions(candidate, blanks: blanks))
      }
    }
    let ticks = candidates.indices.filter { candidates[$0].kind == .tick }
    let others = candidates.indices.filter { candidates[$0].kind != .tick }
    settle(&options, of: ticks, .right, .left)
    settle(&options, of: others, .left, .right)
    settle(&options, of: others, .above, .below)

    // A form keeps its labels on one side. Where a blank could go either way, the rest of the page says.
    var votes: [Blank.Side: CGFloat] = [:]
    var total: CGFloat = 0
    for index in others {
      guard let best = options[index].max(by: { $0.score < $1.score }) else { continue }
      let second = options[index].filter { $0.label.side != best.label.side }.map(\.score).max() ?? 0
      votes[best.label.side, default: 0] += best.score - second
      total += best.score - second
    }
    var claimed: [[CGFloat]: CGFloat] = [:]
    for index in candidates.indices {
      if total > 0, candidates[index].kind != .tick {
        for place in options[index].indices {
          options[index][place].score += 0.22 * (votes[options[index][place].label.side] ?? 0) / total
        }
      }
      if let best = options[index].max(by: { $0.score < $1.score }) {
        claimed[best.phrase] = max(claimed[best.phrase] ?? 0, best.score)
      }
    }
    for index in candidates.indices where candidates[index].label == nil {
      // Words that clearly name another blank only name this one if there is nothing better.
      func worth(_ option: Option) -> CGFloat {
        (claimed[option.phrase] ?? 0) > option.score + 0.12 ? option.score - 0.4 : option.score
      }
      let best = options[index].max { worth($0) < worth($1) }
      if let best, best.label.side != .right || candidates[index].kind == .tick || worth(best) > 0.2 {
        candidates[index].label = best.label
      }
    }
    for index in candidates.indices where candidates[index].label == nil {
      candidates[index].label = signer(at: candidates[index])
    }
    markSharedNames()
    nameRowsOfSquares()
    nameColumnsOfBoxes()
    try nameTicksByColumn()
  }

  /// `Brakes`, with a box each for good, worn and broken: there the name of the row says only half. The headings above
  /// the first row say the rest.
  private mutating func nameTicksByColumn() throws {
    let ticks = candidates.indices.filter { candidates[$0].kind == .tick }
    let rows = Dictionary(grouping: ticks.filter { candidates[$0].label?.side == .left }) { index in
      candidates[index].label.map { [$0.rect.minX, $0.rect.minY] } ?? []
    }.values.filter { $0.count >= 2 }
    guard !rows.isEmpty else { return }
    let bands = Bands(ticks) { candidates[$0].rect }
    /// The topmost box of each column.
    var tops: [Int: CGRect] = [:]
    for index in ticks.sorted(by: { candidates[$0].rect.minY > candidates[$1].rect.minY }) {
      try watch.check()
      let rect = candidates[index].rect
      let next = bands.touching(CGRect(x: rect.midX - 2, y: rect.maxY + 1, width: 4, height: 60))
        .filter { candidates[$0].rect.minY > rect.maxY && abs(candidates[$0].rect.midX - rect.midX) < 4 }
        .min { candidates[$0].rect.minY < candidates[$1].rect.minY }
      tops[index] = next.flatMap { tops[$0] } ?? rect
    }
    /// The words over a column, one or two lines of them. Headings that stand close together are read as one, so only
    /// those nearer to this column than to the next count.
    func heading(of index: Int, pitch: CGFloat) -> (text: String, place: CGPoint)? {
      guard let top = tops[index] else { return nil }
      let over = phraseBands.touching(CGRect(x: top.midX - 1, y: top.maxY, width: 2, height: 44))
        .filter { $0.baseline >= top.maxY - 1 && $0.text.contains(where: \.isLetter) }
        .sorted { $0.baseline < $1.baseline }
      guard let nearest = over.first else { return nil }
      let lines = over.prefix(2).filter { $0.baseline - nearest.baseline < nearest.size * 1.35 }.reversed()
      let words = lines.flatMap { line in
        line.words.filter { line.rect.width < pitch || abs($0.rect.midX - top.midX) < pitch * 0.55 }
      }
      guard let first = words.first else { return nil }
      return (words.map(\.text).joined(separator: " "), CGPoint(x: first.rect.minX, y: nearest.baseline))
    }
    for row in rows {
      let middles = row.map { candidates[$0].rect.midX }.sorted()
      let pitch = zip(middles, middles.dropFirst()).map { $1 - $0 }.min() ?? 0
      let headings = row.compactMap { heading(of: $0, pitch: pitch) }
      guard headings.count == row.count, Set(headings.map(\.place.x)).count == row.count, let first = headings.first,
        headings.allSatisfy({ abs($0.place.y - first.place.y) < 12 })
      else { continue }
      for (index, heading) in zip(row, headings) {
        let name = Self.tidy(candidates[index].label?.text ?? "")
        candidates[index].label?.text = name + ", " + heading.text
      }
    }
  }

  /// Words right in front of one line can't name the rule that happens to run below them as well.
  private mutating func markSharedNames() {
    let taken = Set(
      candidates.filter { $0.label?.side == .left && $0.rect.minX - ($0.label?.rect.maxX ?? 0) < 14 }
        .compactMap { $0.label.map { [$0.rect.minX, $0.rect.minY] } })
    for index in candidates.indices {
      guard let label = candidates[index].label, label.side == .above || label.side == .below else { continue }
      candidates[index].isNamedLikeAnother = taken.contains([label.rect.minX, label.rect.minY])
    }
  }

  /// Several rows of squares for one answer only have a name above the first.
  private mutating func nameRowsOfSquares() {
    let rows = candidates.indices.filter { candidates[$0].kind == .comb }
      .sorted { candidates[$0].rect.maxY > candidates[$1].rect.maxY }
    for (place, index) in rows.enumerated() where candidates[index].label == nil {
      let rect = candidates[index].rect
      let upper = rows[..<place].last { other in
        let above = candidates[other].rect
        return above.minY - rect.maxY < rect.height * 0.6 && above.minY - rect.maxY > -2
          && abs(above.minX - rect.minX) < 3
          && abs(above.height - rect.height) < 2
      }
      if let upper { candidates[index].label = candidates[upper].label }
    }
  }

  /// `Your initials` over the first of several boxes below each other, with a paragraph beside each.
  private mutating func nameColumnsOfBoxes() {
    let boxes = candidates.indices.filter { candidates[$0].origin == .box }
      .sorted { candidates[$0].rect.maxY > candidates[$1].rect.maxY }
    for (place, index) in boxes.enumerated() where candidates[index].label == nil {
      let rect = candidates[index].rect
      let upper = boxes[..<place].last { other in
        let above = candidates[other].rect
        return abs(above.minX - rect.minX) < 2 && abs(above.width - rect.width) < 2
          && abs(above.height - rect.height) < 2
          && above.minY - rect.maxY < 120
      }
      if let upper, let label = candidates[upper].label, label.side == .above { candidates[index].label = label }
    }
  }

  // MARK: - Which way names go

  /// In a column of lines with words between them, or a row of boxes with words between them, every name could
  /// belong to the blank before it or to the one after. Only together do they tell: one way round all of them
  /// find a partner, and the other way round one blank is left without a name and one name without a blank.
  private func settle(_ options: inout [[Option]], of blanks: [Int], _ one: Blank.Side, _ other: Blank.Side) {
    func best(_ index: Int, _ side: Blank.Side) -> Option? {
      options[index].filter { $0.label.side == side }.max { $0.score < $1.score }
    }
    // Lines that share a phrase form a chain.
    var groupOf: [[CGFloat]: Int] = [:]
    var members: [[Int]] = []
    for index in blanks {
      let strong = options[index].contains { $0.label.side != one && $0.label.side != other && $0.score > 0.8 }
      if strong { continue }
      let phrases = [one, other].compactMap { best(index, $0)?.phrase }
      guard !phrases.isEmpty else { continue }
      let found = Set(phrases.compactMap { groupOf[$0] })
      let target = found.min() ?? members.count
      if found.isEmpty { members.append([]) }
      members[target].append(index)
      for old in found where old != target {
        members[target] += members[old]
        members[old] = []
        for (phrase, group) in groupOf where group == old { groupOf[phrase] = target }
      }
      for phrase in phrases { groupOf[phrase] = target }
    }
    for chain in members where chain.count >= 1 {
      var lost: [Blank.Side: CGFloat] = [:]
      var sum: [Blank.Side: CGFloat] = [:]
      var all: [[CGFloat]: Option] = [:]
      // Only lines that look like most of them have to have a name. One may be the frame or the rule above.
      let looks = chain.map { look($0) }
      let usual = Dictionary(grouping: looks) { $0 }.max { ($0.value.count, $0.key) < ($1.value.count, $1.key) }?.key
      for index in chain {
        for side in [one, other] { if let option = best(index, side) { all[option.phrase] = option } }
      }
      guard all.count > 1 || chain.count > 1 else { continue }
      for side in [one, other] {
        var used = Set<[CGFloat]>()
        for (index, look) in zip(chain, looks) {
          guard let option = best(index, side), used.insert(option.phrase).inserted else { continue }
          sum[side, default: 0] += option.score * (look == usual ? 1 : 0.4)
          if option.isNumbered, side == .above { sum[side, default: 0] += 0.2 }
        }
        for (phrase, option) in all where !used.contains(phrase) { lost[side, default: 0] += loneliness(option) }
      }
      let worth = [one, other].map { (sum[$0] ?? 0) - (lost[$0] ?? 0) }
      guard abs(worth[0] - worth[1]) > 0.02 else { continue }
      let winner = worth[0] > worth[1] ? one : other
      for index in chain {
        for place in options[index].indices where options[index][place].label.side == winner {
          options[index][place].score += 0.5
        }
      }
    }
  }

  /// How long and how thick a line is, roughly. The lines of one form are drawn alike.
  private func look(_ index: Int) -> Int {
    let candidate = candidates[index]
    if candidate.kind == .tick { return 0 }
    return Int((candidate.thickness * 4).rounded()) * 10 + (isWide(candidate) ? 1 : 0)
  }

  func isWide(_ candidate: Candidate) -> Bool { candidate.rect.width > contentWidth * 0.85 }

  /// How odd it would be for these words to name nothing. Questions and running text stand alone all the time.
  private func loneliness(_ option: Option) -> CGFloat {
    let text = option.label.text
    if option.isRunning || text.count > 60 || text.hasSuffix(".") || text.hasSuffix("?") || text.hasSuffix(":") {
      return 0
    }
    return option.label.size > textSize * 1.2 ? 0.1 : judge(text).weight < 0 ? 0.2 : 0.6
  }

  // MARK: - Last touches

  /// Cleans the label, reads its purpose, and puts signatures where they belong.
  func finish(_ candidate: inout Candidate) {
    let guide = dateGuide(near: candidate.rect)
    if var label = candidate.label {
      label.text = Self.tidy(label.text)
      candidate.label = label.text.isEmpty ? nil : label
    }
    if candidate.kind != .tick {
      candidate.purpose =
        candidate.label.flatMap { heard.purpose(of: $0.text) } ?? candidate.purpose ?? (guide ? .date : nil)
        ?? candidate.field?.name.flatMap { Blank.Purpose(fieldName: $0) }
    }
    if candidate.purpose == .signature, candidate.kind == .line || candidate.kind == .block { sign(&candidate) }
  }

  /// Whether there is ink where the label of a line would be, right in front of it or right below its start.
  func hasUnreadWords(beside candidate: Candidate) -> Bool {
    guard let line = candidate.lines.first, candidate.rect.width > 50,
      candidate.rect.width < contentWidth * 0.85,
      // Running text below a rule goes on to its end, a caption doesn't.
      picture.isEmpty(CGRect(x: line.hi - 24, y: line.y - 11, width: 22, height: 8), allowing: 0.03),
      picture.isEmpty(CGRect(x: line.lo, y: line.y - 26, width: 40, height: 11), allowing: 0.03)
    else { return false }
    let places = [
      CGRect(x: line.lo - 28, y: line.y, width: 22, height: 7),
      CGRect(x: line.lo + 1, y: line.y - 11, width: 20, height: 7),
    ]
    return places.contains { place in
      guard let look = picture.look(at: place), (0.06...0.45).contains(look.ink) else { return false }
      return wordBands.touching(place).isEmpty
    }
  }

  /// Where on a scan there is ink that nobody has read yet, although a name should be there.
  func unreadPlaces() -> [CGRect] {
    var places: [CGRect] = []
    let blanks = Bands(candidates.map(\.rect)) { $0 }
    /// `near` is the part closest to the blank, `whole` as far as the words may reach.
    func look(_ near: CGRect, _ whole: CGRect) {
      guard let ink = picture.look(at: near)?.ink, (0.02...0.5).contains(ink),
        !wordBands.touching(near).contains(where: { near.intersection($0.rect).width > 3 })
      else { return }
      var whole = whole
      for other in blanks.touching(whole) where !other.contains(near.middle) {
        // Up to the next blank on the same row, and no further.
        if other.maxX <= near.midX, other.maxX > whole.minX {
          whole = CGRect(x: other.maxX, y: whole.minY, width: whole.maxX - other.maxX, height: whole.height)
        } else if other.minX >= near.midX, other.minX < whole.maxX {
          whole.size.width = other.minX - whole.minX
        }
      }
      places.append(whole.insetBy(dx: -2, dy: -3))
    }
    for candidate in candidates.sorted(by: { $0.sureness.sum > $1.sureness.sum })
    where candidate.label == nil && candidate.sureness.sum > -1.5 {
      guard places.count < 24, let line = candidate.lines.first else { break }
      let rect = candidate.frame ?? candidate.rect
      let y = candidate.isRuled ? line.y : rect.midY - 5
      switch candidate.kind {
      case .tick:
        look(
          CGRect(x: rect.maxX + 4, y: rect.midY - 4, width: 12, height: 8),
          CGRect(x: rect.maxX + 2, y: rect.midY - 8, width: 150, height: 16))
      default:
        look(
          CGRect(x: rect.minX - 22, y: y + 1, width: 18, height: 7),
          CGRect(x: rect.minX - 170, y: y - 4, width: 169, height: 16))
        if candidate.isRuled {
          look(
            CGRect(x: line.lo + 2, y: y - 10, width: 18, height: 6),
            CGRect(x: line.lo - 4, y: y - 15, width: 170, height: 13))
        } else {
          look(
            CGRect(x: rect.minX + 2, y: rect.maxY + 4, width: 18, height: 6),
            CGRect(x: rect.minX - 2, y: rect.maxY + 1, width: 170, height: 13))
        }
      }
    }
    return places
  }

  /// One name on one line, even in a tall box.
  private func sign(_ candidate: inout Candidate) {
    candidate.kind = .signature
    guard let first = candidate.lines.first else { return }
    if candidate.lines.count > 1 || (!candidate.isRuled && candidate.rect.height >= 34) {
      candidate.isRuled = false
      let y = candidate.rect.minY + min(candidate.rect.height * 0.28, 16)
      candidate.lines = [.init(lo: first.lo, hi: first.hi, y: y, slope: first.slope)]
    }
    candidate.size = min(24, max(candidate.size, candidate.rect.height * 0.6))
  }

  /// Whether the printed line also runs below the label itself.
  func levelRuns(under label: Label, _ candidate: Candidate) -> Bool {
    levelBands.touching(CGRect(x: label.rect.minX, y: candidate.lines[0].y - 2, width: label.rect.width, height: 3))
      .contains { $0.lo < label.rect.minX + 4 && $0.hi >= candidate.rect.maxX - 2 }
  }

  private func dateGuide(near rect: CGRect) -> Bool {
    phraseBands.touching(rect.insetBy(dx: -70, dy: -12)).contains { phrase in
      Self.isDateGuide(phrase.text) && phrase.text.filter(\.isLetter).count >= 6
    }
  }

  // MARK: - Where a label can be

  private func option(
    _ phrase: Phrase, _ side: Blank.Side, _ score: CGFloat, text: String? = nil
  ) -> Option {
    Option(
      label: Label(text: text ?? phrase.text, side: side, rect: phrase.rect, size: phrase.size), score: score,
      phrase: [phrase.rect.minX, phrase.rect.minY], isRunning: phrase.isRunning,
      isNumbered: phrase.text.firstMatch(of: /^[0-9]{1,2}[a-z]?[.)]?\s/) != nil)
  }

  private func canName(_ phrase: Phrase, isInline: Bool = false) -> Bool {
    let text = phrase.text
    if phrase.isSideways || !isInline && Self.joiners.contains(text.lowercased()) { return false }
    // `I, ________` and `20__`: right in front of a gap in a sentence, anything names it. Only the X that
    // shows where to sign is not a word.
    if isInline, text.contains(where: { $0.isLetter || $0.isNumber }), text.uppercased() != "X" { return true }
    if Self.isDateGuide(text) { return false }
    if text.filter(\.isLetter).count >= 2 || text.hasSuffix(":") && text.contains(where: \.isLetter) { return true }
    // A sum to finish: `14 + 9 =`.
    if text.hasSuffix("="), text.contains(where: \.isNumber) { return true }
    // `1.` or `b)` in front of a line. On a scan the dot may be lost.
    if isScan, isListNumber(phrase) { return true }
    return text.count <= 4 && (text.hasSuffix(".") || text.hasSuffix(")"))
      && text.contains { $0.isLetter || $0.isNumber }
  }

  /// Between two places of which one is enough.
  static let joiners: Set<String> = ["or", "oder", "ou", "o", "of", "eller", "lub"]

  private func lineOptions(_ candidate: Candidate, blanks: Bands<CGRect>) -> [Option] {
    var options: [Option] = []
    let rect = candidate.frame ?? candidate.rect
    guard let line = candidate.lines.first else { return [] }
    let isOnLine = candidate.isRuled && candidate.kind != .comb
    /// Words in a box of their own belong there.
    func isElsewhere(_ phrase: Phrase) -> Bool {
      guard candidate.origin == .box else { return false }
      return closedBoxes.touching(CGRect(origin: phrase.rect.middle, size: .zero)).contains { box in
        box.area < page.area * 0.3 && !box.insetBy(dx: -2, dy: -2).contains(rect.middle)
      } && judge(phrase.text).weight < 1.3
    }

    /// Behind a wall the next column begins.
    func isBehindWall(_ phrase: Phrase) -> Bool {
      let between = max(0, phrase.rect.minX - rect.maxX - 1)
      return hasWall(in: CGRect(x: rect.maxX + 0.5, y: line.y + 1, width: between, height: 6))
    }

    // Left, on the same row.
    let row =
      isOnLine
      ? CGRect(x: rect.minX - 460, y: line.y - 4, width: 461, height: 13)
      : CGRect(x: rect.minX - 460, y: rect.minY, width: 461, height: rect.height)
    let inFront = phraseBands.touching(row).filter { phrase in
      let isInline = isOnLine && rect.minX - phrase.rect.maxX < 7
      guard phrase.rect.maxX <= rect.minX + 3, canName(phrase, isInline: isInline) else { return false }
      // Words in the next column of a text belong to that text, unless dots lead from them to here.
      if phrase.isRunning, rect.minX - phrase.rect.maxX > 16,
        !dotsLead(from: phrase.rect, to: rect, line: phrase.baseline)
      {
        return false
      }
      if isElsewhere(phrase) { return false }
      // A box beside a paragraph is for all of it, not for the line it happens to be level with. A row of squares may
      // stand beside a question that takes two lines.
      if candidate.origin == .box || candidate.origin == .squares && phrase.isRunning, isInParagraph(phrase) {
        return false
      }
      // Beside a tall box, a label stands near the top or in the middle.
      if !isOnLine, rect.height > 40, phrase.rect.maxY < rect.maxY - 26, abs(phrase.rect.midY - rect.midY) > 9 {
        return false
      }
      return isOnLine
        ? (-4...9).contains(phrase.baseline - line.y)
        : phrase.rect.midY > rect.minY - 2 && phrase.rect.midY < rect.maxY + 2
    }.sorted { ($0.rect.maxX, $0.rect.midY) > ($1.rect.maxX, $1.rect.midY) }
    // `Interest received  2  ____` and `Monday  7 pm  ____`: the number of the line and the hour are not its name.
    let isNumbered = inFront.first.map { $0.text.count <= 7 && $0.text.first?.isNumber == true } ?? false
    let left = (isNumbered ? inFront.dropFirst().first { $0.text.count(where: \.isLetter) >= 2 } : nil) ?? inFront.first
    if let left {
      // `A river begins at its ____ and ends at its`: the next line of the text belongs to what comes behind.
      var left = left
      // On a scan the sign in `240 − 75 =` gets lost, and with it what stands before it.
      if isScan, left.text.hasSuffix("="),
        let first = inFront.dropFirst().first(where: { $0.rect.maxX < left.rect.minX }),
        left.rect.minX - first.rect.maxX < left.rect.height * 1.6, first.text.allSatisfy(\.isNumber)
      {
        left = first.joined(with: left)
      }
      let goesOn = phraseBands.touching(CGRect(x: rect.maxX, y: line.y, width: 20, height: 5)).contains {
        $0.rect.minX >= rect.maxX - 2 && abs($0.baseline - line.y) < 4
          && !isBehindWall($0)
      }
      let gap = max(0, rect.minX - left.rect.maxX)
      let between = CGRect(
        x: left.rect.maxX + 1, y: rect.minY + 2, width: max(0, gap - 4), height: max(1, min(rect.height, 12) - 4))
      // The line below a whole row stands in nobody's way.
      let others = blanks.touching(between).filter { $0.minX > left.rect.minX + 1 || $0.maxX < rect.maxX - 1 }
      let isBlocked = gap > 4 && (!others.isEmpty || hasWall(in: between))
      if !isBlocked {
        let whole = wrapped(left)
        let text = explained(left) ?? (goesOn ? clause(left) : continued(left) ?? whole ?? clause(left))
        var named = option(
          left, .left, max(0.35, 0.95 - gap / 320) + (left.text.hasSuffix(":") ? 0.1 : 0), text: text)
        if text == whole { named.label.ending = left.text }
        options.append(named)
      }
    }

    if left == nil, isOnLine, let before = lineEnd(before: rect, line: line.y, blanks: blanks) {
      options.append(before)
    }

    // Right: `________ (name of tenant)`, `________ Chair`, and `____ I have read the rules.`
    let after = phraseBands.touching(CGRect(x: rect.maxX - 1, y: line.y - 3, width: 24, height: 10)).filter {
      $0.rect.minX >= rect.maxX - 2 && abs($0.baseline - line.y) < 6
        && !isBehindWall($0)
    }.min { $0.rect.minX < $1.rect.minX }
    if let after {
      if after.text.hasPrefix("("), let end = after.text.firstIndex(of: ")") {
        let words = String(after.text[after.text.index(after: after.text.startIndex)..<end])
        if words.filter(\.isLetter).count >= 2, !Self.isDateGuide(words), !Signatory.isSeal(words) {
          options.append(option(after, .right, 1.0, text: words))
        }
      } else if isOnLine, canName(after), !Self.isUnit(after.text), !Signatory.isSeal(after.text),
        abs(after.baseline - line.y) < (rect.width < 110 ? 6 : 4), !after.text.hasSuffix(":"),
        !after.isRunning || rect.width < 80
      {
        // `____, born on ____`: words that go on with a sentence sooner belong to the next blank. A whole sentence
        // behind a short line is what one puts one's initials to.
        let isPoint = rect.width < 110 && after.words.count > 3 && after.text.first?.isUppercase == true
        let base = after.text.first?.isLowercase == true || after.text.first == "," ? 0.42 : isPoint ? 0.95 : 0.62
        options.append(option(after, .right, base - max(0, after.rect.minX - rect.maxX) / 60))
      }
    }

    // Below, in small print.
    let bottom = candidate.lines.count > 1 ? rect.minY : min(rect.minY, line.y)
    if candidate.kind != .block || isOnLine {
      let below = phraseBands.touching(CGRect(x: rect.minX - 4, y: bottom - 30, width: rect.width + 4, height: 30))
        .filter {
          let gap = bottom - ($0.baseline + $0.size * 0.72)
          // Further down, only words set to match the line still belong to it.
          let isMatched = abs($0.rect.minX - rect.minX) < 6 || abs($0.rect.midX - rect.midX) < 6
          return (-2...(isMatched ? 20 : 9)).contains(gap) && $0.rect.minX >= rect.minX - 6 && $0.rect.minX < rect.maxX
        }.max { left, right in
          (left.rect.maxY.rounded(), -left.rect.minX) < (right.rect.maxY.rounded(), -right.rect.minX)
        }
      // A caption is never larger than the text of the page. A heading after a short rule is.
      if let below, below.rect.width <= max(rect.width * 1.12, 60),
        below.size <= max(9.5, textSize * (isScan ? 1.4 : 1.15)) || below.size < 12.5 && judge(below.text).isClear,
        canName(below), !below.isRunning, !isParagraph(below)
      {
        let gap = bottom - (below.baseline + below.size * 0.72)
        let isMatched = abs(below.rect.minX - rect.minX) < 8 || abs(below.rect.midX - rect.midX) < 8
        let base: CGFloat = (isOnLine ? 0.86 : 0.5) - (isMatched ? 0 : 0.12)
        options.append(option(below, .below, max(0.2, base - max(0, gap) * 0.045)))
      }
    }

    // Above, starting at the same edge.
    let ceiling = isOnLine ? line.y + 7 : rect.maxY - 2
    // The first of several lines is as far from its name as it is from the next line.
    let pitch = candidate.lines.count > 1 ? line.y - candidate.lines[1].y : 0
    let reach: CGFloat = isOnLine ? max(34, pitch + 22) : 24
    let above = phraseBands.touching(CGRect(x: rect.minX - 8, y: ceiling, width: rect.width + 8, height: reach)).filter
    {
      $0.baseline >= ceiling && $0.baseline <= ceiling + reach && Self.start(of: $0) >= rect.minX - 10
        && $0.rect.minX < rect.minX + max(12, rect.width * 0.5) && canName($0) && !onlyCounts($0)
        // Further up stand the headings of panels. Only `5. Draw a bridge` still belongs to the box.
        && (isOnLine || $0.baseline <= ceiling + 17 || rect.height > 41 && $0.text.first?.isNumber == true)
    }.min { left, right in (left.baseline.rounded(), left.rect.minX) < (right.baseline.rounded(), right.rect.minX) }
    // `PAY TO ____` and below it a line with `DOLLARS` behind it: what stands above names another one.
    // Words with the number of a question belong to the line under them, whatever stands under that.
    let counted: CGFloat = isOnLine && above.map { isInNumberedForm($0.rect) } == true ? 0.3 : 0
    if let above, isOnLine, !isElsewhere(above), let asked = question(over: above) {
      var named = option(
        asked, .above, 0.66 + counted - (above.baseline - ceiling) * 0.011, text: Asking.firstPart(of: asked.text))
      named.label.size = above.size
      options.append(named)
    } else if let above, !above.isRunning, !isElsewhere(above),
      !isOnLine || !isAnswer(above) && !hasUnit(beside: candidate)
    {
      let gap = above.baseline - ceiling
      let base: CGFloat = isOnLine ? 0.66 : 0.84
      let isTitle = above.size > textSize * 1.3
      options.append(
        option(
          above, .above, base + counted - gap * 0.011 - (isTitle ? 0.3 : 0) + (above.text.hasSuffix(":") ? 0.12 : 0),
          text: joined(above)))
    }
    if options.isEmpty, isOnLine, let before = leadIn(to: rect, line: line.y, blanks: blanks) {
      options.append(option(before, .above, 0.4))
    }
    // Halfway up a tall row.
    if options.isEmpty, isOnLine,
      let before = phraseBands.touching(CGRect(x: rect.minX - 240, y: line.y + 4, width: 238, height: 12)).filter({
        $0.rect.maxX < rect.minX && (9...13).contains($0.baseline - line.y) && !$0.isRunning && canName($0)
      }).max(by: { $0.rect.maxX < $1.rect.maxX })
    {
      options.append(option(before, .left, 0.5))
    }
    return options
  }

  /// `My name is ____ and my account number is` at the end of a line of text, and the blank at the start of the next.
  private func lineEnd(before rect: CGRect, line y: CGFloat, blanks: Bands<CGRect>) -> Option? {
    let above = phraseBands.touching(CGRect(x: content.minX, y: y + 8, width: content.width, height: textSize * 3))
      .filter { $0.baseline - y > textSize * 0.9 && $0.baseline - y < textSize * 2.6 }
    guard let next = above.min(by: { $0.baseline < $1.baseline })?.baseline,
      let last = above.filter({ abs($0.baseline - next) < 3 }).max(by: { $0.rect.maxX < $1.rect.maxX }),
      last.rect.maxX > rect.maxX, last.rect.minX > rect.minX + 20, last.words.count > 1,
      let end = last.text.last, end.isLetter || end == ",",
      last.text.first(where: \.isLetter)?.isLowercase == true
    else { return nil }
    // The line above has a blank of its own, right before these words and none after them.
    let row = blanks.touching(CGRect(x: rect.minX - 4, y: last.baseline, width: content.width + 8, height: 3))
    guard row.contains(where: { abs($0.maxX - last.rect.minX) < 24 }),
      !row.contains(where: { $0.minX > last.rect.maxX - 2 })
    else { return nil }
    var found = option(last, .left, 0.9, text: clause(last))
    // They stand right in front of it, the way one reads.
    let height = last.rect.height
    found.label.rect = CGRect(x: rect.minX - 2, y: y - height * 0.22, width: 0, height: height)
    return found
  }

  /// `… the following tool:` at the end of a line of text speaks of the empty line below it.
  private func leadIn(to rect: CGRect, line y: CGFloat, blanks: Bands<CGRect>) -> Phrase? {
    let area = CGRect(x: rect.minX - 40, y: y + 14, width: rect.width + 40, height: 20)
    return phraseBands.touching(area).first { phrase in
      let behind = CGRect(x: phrase.rect.maxX + 1, y: phrase.baseline, width: 60, height: 3)
      return phrase.text.hasSuffix(":") && (14...34).contains(phrase.baseline - y) && blanks.touching(behind).isEmpty
    }
  }

  /// Words above a line that are no label for it: the end of a paragraph, or an answer that is already
  /// there, with its own label in smaller print above.
  private func isAnswer(_ phrase: Phrase) -> Bool {
    if phrase.text.hasSuffix(":") || phrase.text.hasSuffix("?") { return false }
    // Words read from a scan are measured less exactly.
    let slack: CGFloat = isScan ? 4 : 2.5
    let before = phraseBands.touching(
      CGRect(x: phrase.rect.minX - 2, y: phrase.baseline + phrase.size * 0.7, width: 8, height: phrase.size * 1.8)
    ).filter { abs($0.rect.minX - phrase.rect.minX) < slack && $0.baseline > phrase.baseline + phrase.size * 0.7 }
    return before.contains { upper in
      if upper.size < phrase.size * (isScan ? 0.78 : 0.85) { return true }
      guard upper.baseline - phrase.baseline < phrase.size * 1.8 else { return false }
      // Two lines can be a long question. Three are a paragraph, however narrow the column is.
      let higher = CGRect(
        x: upper.rect.minX - 2, y: upper.baseline + upper.size * 0.7, width: 8, height: upper.size * 1.1)
      return upper.text.count > 50
        || phraseBands.touching(higher).contains {
          abs($0.rect.minX - upper.rect.minX) < slack && $0.baseline > upper.baseline + upper.size * 0.7
            && abs($0.size - upper.size) < slack * 0.6
        }
    }
  }

  /// Whether a line of words has another one right above or below it that begins at the same edge.
  private func isInParagraph(_ phrase: Phrase) -> Bool {
    guard phrase.words.count > 3 || phrase.text.first?.isLowercase == true else { return false }
    let isLong = phrase.text.count > 50
    let around = CGRect(
      x: phrase.rect.minX - 2, y: phrase.baseline - phrase.size * 1.8, width: 8, height: phrase.size * 3.8)
    return phraseBands.touching(around).contains { other in
      abs(other.rect.minX - phrase.rect.minX) < 3 && abs(other.size - phrase.size) < 1.5
        && (isLong || other.words.count > 3)
        && (phrase.size * 0.8...phrase.size * 1.8).contains(abs(other.baseline - phrase.baseline))
    }
  }

  /// Words that are part of running text, such as a footnote below a rule.
  private func isParagraph(_ phrase: Phrase) -> Bool {
    guard phrase.text.count > 28 else { return phrase.text.first?.isNumber == true && phrase.words.count > 3 }
    let next = phraseBands.touching(
      CGRect(x: phrase.rect.minX, y: phrase.baseline - phrase.size * 1.7, width: phrase.rect.width, height: phrase.size)
    )
    return next.contains { $0.baseline < phrase.baseline - 3 && $0.text.count > 20 } || phrase.text.count > 70
  }

  /// The part of a sentence that leads up to a blank, or the whole label if it isn't a sentence.
  private func clause(_ phrase: Phrase) -> String {
    let words = phrase.words.map(\.text)
    let isInSentence = words.count > 1 && phrase.text.first?.isLowercase == true || words.count > 9
    guard isInSentence, !phrase.text.hasSuffix(":") else { return joined(phrase) }
    var kept: [String] = []
    for word in words.reversed() {
      if !kept.isEmpty, let last = word.last, ".,;:".contains(last) { break }
      kept.insert(word, at: 0)
    }
    return kept.suffix(6).joined(separator: " ")
  }

  /// Adds the line above when a label was too long for one line.
  private func joined(_ phrase: Phrase) -> String {
    guard let first = phrase.text.first(where: { $0.isLetter || $0.isNumber }), first.isLowercase,
      phrase.words.count <= 8
    else { return phrase.text }
    let above = phraseBands.touching(
      CGRect(x: phrase.rect.minX, y: phrase.baseline + phrase.size * 0.8, width: 10, height: phrase.size)
    ).first {
      abs($0.rect.minX - phrase.rect.minX) < 3 && abs($0.size - phrase.size) < 1.5
        && (phrase.size * 0.9...phrase.size * 1.7).contains($0.baseline - phrase.baseline) && $0.text.count < 60
        && !$0.text.hasSuffix(":") && !$0.text.hasSuffix(".")
    }
    return above.map { $0.text + " " + phrase.text } ?? phrase.text
  }

  /// Of a long question, what stands before the brackets that explain it, if its last words are only a part of those.
  private func explained(_ phrase: Phrase) -> String? {
    guard let bracket = phrase.text.firstIndex(of: "("), phrase.words.count > 9, phrase.text.hasSuffix(")"),
      !clause(phrase).contains("(")
    else { return nil }
    let asked = phrase.text[..<bracket].trimmingCharacters(in: .whitespaces)
    return asked.split(separator: " ").count > 1 ? asked : nil
  }

  /// `Exemption from Foreign Account Tax` / `Compliance Act (FATCA) reporting` / `code (if any) ____`: the end of a question
  /// in narrow lines, with the lines before it.
  private func wrapped(_ phrase: Phrase) -> String? {
    guard !phrase.isRunning, phrase.words.count <= 4, phrase.text.first?.isLowercase == true else { return nil }
    let lines = lines(endingWith: phrase)
    let text = lines.map(\.text).joined(separator: " ")
    guard lines.count > 1, text.count <= 90, lines[0].text.first?.isUppercase == true,
      lines.dropLast().allSatisfy({ $0.text.last.map { $0.isLetter || $0 == "," } == true })
    else { return nil }
    return text
  }

  /// The whole of a label whose second line stands below, such as `Name of parent or` / `guardian`.
  private func continued(_ phrase: Phrase) -> String? {
    guard phrase.words.count <= 8, let last = phrase.text.last,
      last.isLetter || last == "," || last == "/" || last == "-",
      phrase.text.first?.isLowercase == false
    else { return nil }
    let below = phraseBands.touching(
      CGRect(x: phrase.rect.minX, y: phrase.baseline - phrase.size * 1.6, width: 10, height: phrase.size)
    ).first {
      abs($0.rect.minX - phrase.rect.minX) < 3 && abs($0.size - phrase.size) < 1.5 && $0.words.count <= 6
        && (phrase.size * 0.8...phrase.size * 1.6).contains(phrase.baseline - $0.baseline)
        && $0.text.first?.isLowercase == true
    }
    return below.map { phrase.text + " " + $0.text }
  }

  private func tickOptions(_ rect: CGRect) -> [Option] {
    let height = max(rect.height, 10)
    let row = CGRect(x: rect.maxX - 1, y: rect.midY - height / 2, width: 30, height: height)
    func isLevel(_ phrase: Phrase) -> Bool { abs(phrase.rect.midY - rect.midY) < max(6, phrase.rect.height * 0.55) }
    // Most boxes stand in front of their words. The closer the words, the more likely they belong.
    func score(_ gap: CGFloat, _ side: Blank.Side) -> CGFloat {
      (side == .right ? 0.95 : 0.8) - max(0, gap - min(4, rect.width * 0.4)) / 36
    }
    var options: [Option] = []
    if let right = phraseBands.touching(row).filter({
      $0.rect.minX >= rect.maxX - 1 && isLevel($0) && $0.text.contains { $0.isLetter || $0.isNumber }
        && !isWalled(rect, $0.rect)
    })
    .min(by: { $0.rect.minX < $1.rect.minX }) {
      options.append(option(right, .right, max(0.1, score(right.rect.minX - rect.maxX, .right))))
    }
    let before = CGRect(x: rect.minX - 640, y: rect.midY - height / 2, width: 641, height: height)
    if let left = phraseBands.touching(before).filter({
      $0.rect.maxX <= rect.minX + 1 && isLevel($0) && canName($0)
        && (rect.minX - $0.rect.maxX > 24 || !isWalled($0.rect, rect))
    })
    .max(by: { $0.rect.maxX < $1.rect.maxX }) {
      let gap = rect.minX - left.rect.maxX
      options.append(option(left, .left, gap < 24 ? max(0.12, score(gap, .left)) : 0.42 - gap / 6400))
    }
    for side in [Blank.Side.above, .below] {
      let area = CGRect(
        x: rect.minX - 4, y: side == .above ? rect.maxY : rect.minY - 12, width: rect.width + 8, height: 12)
      if let near = phraseBands.touching(area).filter({
        abs($0.rect.midX - rect.midX) < max(8, $0.rect.width * 0.25) && $0.text.contains { $0.isLetter || $0.isNumber }
          && (side == .above ? $0.baseline >= rect.maxY - 1 : $0.rect.maxY <= rect.minY + 3 && !isParted(rect, $0.rect))
      }).min(by: { abs($0.rect.midY - rect.midY) < abs($1.rect.midY - rect.midY) }) {
        options.append(option(near, side, 0.55))
      }
    }
    return options
  }

  /// Whether an upright line stands between two things, apart from their own outlines.
  private func isWalled(_ left: CGRect, _ right: CGRect) -> Bool {
    let between = CGRect(x: left.maxX + 1.6, y: left.midY - 1, width: right.minX - left.maxX - 3.2, height: 2)
    return between.width > 0 && hasWall(in: between)
  }

  /// Whether a line much longer than a box runs between it and the words under it, which name something else then. Over
  /// a box it can be the line below the heading of its column.
  private func isParted(_ box: CGRect, _ words: CGRect) -> Bool {
    let between = CGRect(x: box.midX - 1, y: words.maxY - 1, width: 2, height: max(0, box.minY - words.maxY))
    return levelBands.touching(between).contains { $0.length > box.width * 3 }
  }

  // MARK: - Tidy labels

  static func tidy(_ text: String) -> String {
    var text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    text = String(text.prefix(Limits.labelLength))
    // `12.`, `4a)` and `(b)` say where the question is, not what it is.
    if let number = text.firstMatch(of: /^\(?(?:[0-9]{1,3}(?:\.[0-9]{1,2})?[a-z]?|[a-zA-Z]|[ivx]{1,4})[.)]\s+(?=\S)/)
      ?? text.firstMatch(of: /^[0-9]{1,2}[a-z]?\s+(?=[\p{Lu}])/)
    {
      text.removeSubrange(number.range)
    }
    // `. From` goes on behind the blank before.
    let words = text.drop { ".,;:) ".contains($0) }
    if words.first?.isLetter == true { text = String(words) }
    let ends = CharacterSet(charactersIn: ":*_.…•·|").union(.whitespaces)
    let starts = CharacterSet(charactersIn: "*_…•·|:,;–—-").union(.whitespaces)
    while let last = text.unicodeScalars.last, ends.contains(last) { text.unicodeScalars.removeLast() }
    // `Phone: (` in front of `___) ___-____`.
    if text.hasSuffix("("), text.count > 3 {
      text.removeLast()
      while let last = text.unicodeScalars.last, ends.contains(last) { text.unicodeScalars.removeLast() }
    }
    while let first = text.unicodeScalars.first, starts.contains(first) { text.unicodeScalars.removeFirst() }
    return text
  }
}
