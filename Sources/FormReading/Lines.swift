import CoreGraphics
import Foundation

// Printed lines to write on.
extension BlankFinder {
  /// Words that stand on a line, or just above it.
  func textOn(_ rule: Rule) -> [Word] {
    wordBands.touching(CGRect(x: rule.lo, y: rule.near - 2, width: rule.length, height: 16)).filter { word in
      let above = word.baseline - rule.far
      let shared = overlap(word.rect.minX...word.rect.maxX, rule.along)
      return above > -1.5 && above < max(5, word.size * 0.5) && shared > min(1.5, word.rect.width * 0.3)
        && (shared > word.rect.width * 0.5 || word.rect.midX < rule.lo + 4)
    }
  }

  /// The height of the row above a line, if there is a line just like it above or below with a single line of words in
  /// between. A heading that is underlined all the way across has more than that.
  private func pitch(of rule: Rule) -> CGFloat? {
    levelBands.touching(CGRect(x: rule.lo, y: rule.across - 48, width: rule.length, height: 96)).filter { twin in
      let (low, high) = (min(twin.across, rule.across), max(twin.across, rule.across))
      guard abs(twin.lo - rule.lo) < 3, abs(twin.hi - rule.hi) < 3, high - low >= 16 else { return false }
      let isSideOfBox = closedBoxes.touching(twin.levelRect().insetBy(dx: 0, dy: -2)).contains {
        min(abs($0.minY - twin.far), abs($0.maxY - twin.near)) < 2 && $0.width > twin.length * 0.9
      }
      if isSideOfBox { return false }
      let between = wordBands.touching(CGRect(x: rule.lo, y: low, width: rule.length, height: high - low)).filter {
        $0.baseline > low - 1 && $0.baseline < high - 4
      }.map(\.baseline)
      return (between.max() ?? 0) - (between.min() ?? 0) < 4
    }.map { abs($0.across - rule.across) }.min()
  }

  /// `Name` at the start of a row whose line runs below it: the rest of the row is for the answer. The words stand on
  /// the line or halfway up the row, where there is no room to write below them.
  private func textAtStart(of rule: Rule) -> [Word] {
    let pitch = pitch(of: rule)
    // The name over the first of several empty lines stands above all of them.
    let below = CGRect(x: rule.lo, y: rule.near - 30, width: rule.length, height: 29)
    let hasEmptyLineBelow = levelBands.touching(below).contains { next in
      abs(next.lo - rule.lo) < 3 && abs(next.hi - rule.hi) < 3 && rule.near - next.far > 8
        && wordBands.touching(CGRect(x: rule.lo, y: next.far, width: rule.length, height: rule.near - next.far - 2))
          .allSatisfy {
            $0.baseline < next.far - 1 || $0.baseline > rule.near - 2
          }
    }
    let row = wordBands.touching(CGRect(x: rule.lo - 2, y: rule.far, width: rule.length + 2, height: 24)).filter {
      word in
      let above = word.baseline - rule.far
      let isHalfway = pitch.map { abs(above + word.size * 0.35 - $0 / 2) < 3 && above < 13 } ?? false
      return above > 1 && (above < (hasEmptyLineBelow ? 5 : max(6, word.size * 1.1)) || isHalfway)
        && word.rect.minX > rule.lo - 3
    }.sorted { $0.rect.minX < $1.rect.minX }
    guard let first = row.first, let last = row.last, first.rect.minX < rule.lo + 12,
      last.rect.maxX < rule.lo + rule.length * 0.55
    else { return [] }
    return row
  }

  /// The free height above a line, up to the next thing printed there.
  func clearance(above rule: Rule, from lo: CGFloat, to hi: CGFloat) -> CGFloat {
    let reach: CGFloat = 40
    let inset = min(4, (hi - lo) * 0.1)
    let area = CGRect(x: lo + inset, y: rule.far + 0.6, width: max(1, hi - lo - inset * 2), height: reach)
    var top = min(page.maxY, rule.far + reach)
    for word in wordBands.touching(area) where word.baseline > rule.far + 1 {
      // The boxes around words on a scan reach a little too far, so the next word can seem to begin over the line.
      let isBeside = !(lo...hi).contains(word.rect.midX) && overlap(word.rect.minX...word.rect.maxX, lo...hi) < 8
      if !isScan || !isBeside { top = min(top, word.rect.minY) }
    }
    // Dust on a scan makes very short lines, which are in nobody's way.
    for other in levelBands.touching(area)
    where other.near > rule.far + 0.6 && (!isScan || other.length > min(10, rule.length * 0.3)) {
      top = min(top, other.near)
    }
    for picture in pictures where !isScan && picture.intersects(area) && picture.area < page.area * 0.3 {
      top = min(top, max(rule.far, picture.minY))
    }
    for drawing in drawings.touching(area) where drawing.minY > rule.far - 1 {
      top = min(top, max(rule.far, drawing.minY))
    }
    return max(0, top - rule.far)
  }

  /// A line through words, not under them.
  private func strikes(_ rule: Rule) -> Bool {
    let struck = wordBands.touching(rule.levelRect().insetBy(dx: 0, dy: -0.5)).filter { word in
      let above = rule.across - word.baseline
      return above > word.size * 0.12 && above < word.size * 0.75
    }
    let covered = struck.reduce(0) { $0 + overlap($1.rect.minX...$1.rect.maxX, rule.along) }
    return covered > rule.length * 0.12
  }

  /// A printed line that could be written on, before anything is known about its label.
  private struct Place {
    var rule: Rule
    var lo: CGFloat
    var hi: CGFloat
    var clear: CGFloat
    var ownLabel: Label?
    /// The whole line, if its name stands at the start of the row above it and there are more rows like it.
    var row: CGRect?
    var sureness: Sureness
    var isTyped: Bool { rule.source == .underscores || rule.source == .dots }
  }

  func writingLines() throws -> [Candidate] {
    let used = Bands(candidates.flatMap { $0.groups.flatMap { $0 } + [$0.rect] }) { $0 }
    let open = openTops()
    let indices = level.indices.filter {
      (!edges.contains($0) || open.contains($0)) && level[$0].source != .edge
        && level[$0].length >= (level[$0].source == .underscores ? 9 : 14)
    }
    // Where most dotted lines lead to a number, the rest do too, even if their number couldn't be read.
    let dotted = Set(indices.filter { level[$0].source == .dots || level[$0].isBroken })
    var leaders = dotted.filter { isLeader(level[$0]) }
    // A list of prices can have plain lines as well, or prices nobody could read. One such line says little.
    let others = indices.filter { index in
      !leaders.contains(index) && level[index].source != .underscores
        && (dotted.contains(index) ? isScan && leadsToInk(level[index]) : leadsToNumber(level[index]))
    }
    if others.count >= 3 { leaders.formUnion(others) }
    let dottedLeaders = leaders.intersection(dotted).count
    let areAllLeaders = dottedLeaders >= 2 && dottedLeaders * 2 >= dotted.count
    var places: [Place] = []
    for index in indices where !leaders.contains(index) && !(areAllLeaders && dotted.contains(index)) {
      try watch.check()
      let rule = level[index]
      let onTop = CGRect(x: rule.lo, y: rule.far - 1, width: rule.length, height: 3)
      let isUsed = used.touching(onTop).contains {
        overlap($0.minX...$0.maxX, rule.along) > rule.length * 0.5 && abs($0.minY - rule.far) < 3
      }
      if !isUsed, !isEdgeOfBox(rule), let place = place(for: rule) { places.append(place) }
    }
    places.sort { ($0.rule.far, -$0.lo) > ($1.rule.far, -$1.lo) }
    alignRows(&places)
    return joinedAcrossMarks(try stacked(places))
  }

  /// Lines that close a box below them and run on well past it, with nothing closed above them. One writes on such a line,
  /// and the box under it belongs to the next question.
  private func openTops() -> Set<Int> {
    let floors = Set(faces.map(\.bottom))
    let below = Dictionary(grouping: faces, by: \.top).filter { !floors.contains($0.key) }
    return Set(
      below.filter { index, boxes in
        let rule = level[index]
        let closed = boxes.reduce(0) { $0 + $1.rect.width }
        return rule.length >= 120 && rule.length - closed > max(60, rule.length * 0.15)
          && isInNumberedForm(above: rule)
      }.keys)
  }

  /// Whether the question of a numbered form stands over a line, with room between.
  private func isInNumberedForm(above rule: Rule) -> Bool {
    phraseBands.touching(CGRect(x: rule.lo, y: rule.far + 9, width: 40, height: 20)).contains {
      $0.baseline > rule.far + 9 && isInNumberedForm($0.rect)
    }
  }

  /// In rows that look the same, all answers begin where the longest name leaves room for them.
  private func alignRows(_ places: inout [Place]) {
    let rows = places.indices.filter { places[$0].row != nil }
    for (_, alike) in Dictionary(
      grouping: rows, by: { Int(places[$0].rule.lo / 3) * 10_000 + Int(places[$0].rule.hi / 3) })
    where alike.count > 1 {
      let start = alike.map { places[$0].lo }.max() ?? 0
      for index in alike where places[index].hi - start > places[index].rule.length * 0.4 { places[index].lo = start }
    }
  }

  /// On a scan, the straight part of a side of a box with round corners looks like a line of its own.
  private func isEdgeOfBox(_ rule: Rule) -> Bool {
    guard isScan else { return false }
    // The other sides start a little way off both ends, where the corners bend.
    func hasSide(_ x: CGFloat, _ direction: CGFloat, goingDown: Bool) -> Bool {
      let area = CGRect(x: min(x, x + direction * 12), y: rule.across - 12, width: 12, height: 24)
      return uprightBands.touching(area).contains { side in
        side.length > 14
          && (goingDown
            ? abs(side.hi - rule.across) < 12 && side.lo < rule.across - 14
            : abs(side.lo - rule.across) < 12 && side.hi > rule.across + 14)
      }
    }
    if [true, false].contains(where: {
      hasSide(rule.lo, -1, goingDown: $0) && hasSide(rule.hi, 1, goingDown: $0)
    }) {
      return true
    }
    // A box with its name set into its upper side: the line behind the name ends in a corner, and in front of the name
    // there is a little more of it.
    if hasSide(rule.hi, 1, goingDown: true),
      let name = phraseBands.touching(CGRect(x: rule.lo - 12, y: rule.across - 2, width: 12, height: 4)).first(where: {
        $0.rect.maxX < rule.lo + 2 && abs($0.rect.midY - rule.across) < $0.rect.height * 0.5
      }),
      levelBands.touching(CGRect(x: name.rect.minX - 14, y: rule.across - 2, width: 12, height: 4)).contains(where: {
        $0.hi < name.rect.minX + 2 && abs($0.across - rule.across) < 1.5
      })
    {
      return true
    }
    return closedBoxes.touching(rule.levelRect().insetBy(dx: 0, dy: -3)).contains { box in
      min(abs(box.minY - rule.across), abs(box.maxY - rule.across)) < 2.6
        && overlap(box.minX...box.maxX, rule.along) > rule.length * 0.8 && box.width < rule.length * 1.35
    }
  }

  private func place(for rule: Rule) -> Place? {
    let isTyped = rule.source == .underscores || rule.source == .dots
    guard rule.thickness <= 2.8, rule.hi > page.minX, rule.lo < page.maxX, !strikes(rule) else { return nil }
    // Staves, double lines and ruled paper for music sit too close together to write between.
    let twins = levelBands.touching(
      CGRect(x: rule.lo, y: rule.near - 9, width: rule.length, height: 9 + rule.thickness))
    // The lower edge of a frame can be as close, but it goes on past the line, and past the words in front of it.
    let isNamed = wordBands.touching(CGRect(x: rule.lo - 8, y: rule.far, width: 8, height: 5)).contains {
      $0.rect.maxX <= rule.lo + 2
    }
    let shared = twins.filter { twin in
      twin.far < rule.near - 0.3 && !(isNamed && twin.lo < rule.lo - 12 && twin.hi > rule.hi + 2)
        && (rule.near - twin.far < 4 || abs(twin.lo - rule.lo) < 8 && abs(twin.hi - rule.hi) < 8)
    }.reduce(0) { $0 + overlap($1.along, rule.along) }
    if !isTyped, shared > rule.length * 0.7 { return nil }

    var sureness: Sureness
    switch rule.source {
    case .underscores: sureness = Sureness("typed line", rule.length >= 18 ? 1 : 0.3)
    case .dots: sureness = Sureness("typed dots", 0.2)
    case .drawn, .scanned, .edge: sureness = rule.isBroken ? Sureness("dotted line", -0.7) : Sureness("line", -1.2)
    }
    let behind = CGRect(x: rule.hi - 0.5, y: rule.far, width: 2, height: 6)
    if rule.source == .underscores,
      wordBands.touching(behind).contains(where: { $0.rect.minX > rule.hi - 1 && "'\"`".contains($0.text.prefix(1)) })
    {
      sureness.add("part of a program", -2.5)
    }
    if !isTyped {
      if rule.thickness > 1.6 { sureness.add("thick", -0.8) }
      if rule.lo < content.minX - 12, rule.hi > content.maxX + 12 {
        sureness.add("reaches past all words, like a fold or a place to cut", -2)
      } else if min(rule.lo - page.minX, page.maxX - rule.hi) < 8, content.width < page.width - 40 {
        sureness.add("runs to the edge of the paper", -2)
      }
      if !isInNumberedForm(above: rule), isAxis(rule) { sureness.add("axis of a graph", -3) }
      if isStroke(rule) { sureness.add("part of something drawn", -3) }
      if isTableRule(rule) { sureness.add("between the rows of a table", -2.5) }
    }

    var lo = rule.lo
    var row: CGRect?
    var label: Label?
    var standing = textOn(rule).sorted { $0.rect.minX < $1.rect.minX }
    if standing.isEmpty, !isTyped {
      standing = textAtStart(of: rule)
      if !standing.isEmpty {
        // A list looks just like a form whose names stand at the start of each row. `Phone` is a question,
        // `Phone repairs` is something a shop does.
        let text = standing.map(\.text).joined(separator: " ")
        sureness.add("words well above the line", Asking.isNothingElse(text) ? -0.4 : -1.4)
      }
    }
    if let last = standing.last {
      // Words at the start of a line can be its label. Words all along it mean it is already used.
      guard !isTyped, standing.count <= 7 else { return nil }
      let free = rule.hi - last.rect.maxX - 4
      let covered = standing.reduce(0) { $0 + $1.rect.width }
      guard free >= max(36, rule.length * 0.42), let first = standing.first, first.rect.minX - rule.lo < 12,
        last.rect.maxX - first.rect.minX < covered * 1.5 + 6
      else { return nil }
      var text = standing.map(\.text).joined(separator: " ")
      let startsBefore = first.rect.minX < rule.lo - 1
      if startsBefore,
        let whole = phraseBands.touching(first.rect).first(where: { phrase in
          phrase.rect.minX < first.rect.minX - 2 && phrase.words.contains { $0.rect == first.rect }
        })
      {
        // The line starts below the last letters of its name.
        text = whole.words.filter { $0.rect.maxX <= last.rect.maxX + 1 }.map(\.text).joined(separator: " ")
      }
      label = Label(
        text: text, side: .left, rect: standing.reduce(CGRect.null) { $0.union($1.rect) }, size: first.size)
      let inFront =
        !startsBefore
        && wordBands.touching(CGRect(x: rule.lo - 12, y: rule.far, width: 12, height: 5)).contains {
          $0.rect.maxX <= rule.lo + 2 && abs($0.baseline - last.baseline) < 3 && $0.text.count > 1
        }
      if first.rect.minX < rule.lo + 12, pitch(of: rule) != nil { row = rule.levelRect() }
      // `Name: ____` with words on the line: what stands there is the answer.
      if inFront || isAnswered(text) { sureness.add("already has an answer", -5) }
      if Self.joiners.contains(text.lowercased()) { sureness.add("between two places of which one is enough", -3) }
      if !text.hasSuffix(":"), row == nil, isHeading(standing, over: rule) {
        sureness.add("rule under a heading", -3)
      } else if !text.hasSuffix(":"), row == nil, leadsToText(rule) {
        sureness.add("what it speaks of stands below", -2)
      }
      lo = last.rect.maxX + 4
    } else if !isTyped, let wall = wallAtStart(of: rule) {
      lo = wall
    }
    let clear = clearance(above: rule, from: lo, to: rule.hi)
    guard clear >= 7.5, hasRoom(above: rule, from: lo) else { return nil }
    if clear < 10 { sureness.add("hardly any room", clear < 9 ? -1.4 : -0.5) }
    return Place(rule: rule, lo: lo, hi: rule.hi, clear: clear, ownLabel: label, row: row, sureness: sureness)
  }

  /// Where one writes on a line that runs on to the left, under the margin of the form: behind the upright line that parts
  /// the margin from the questions. The question over the line begins right behind it as well.
  private func wallAtStart(of rule: Rule) -> CGFloat? {
    let start = CGRect(x: rule.lo + 6, y: rule.far + 3, width: rule.length * 0.15, height: 2)
    let walls = uprightBands.touching(start).filter { $0.lo < rule.far + 3 && $0.hi > rule.far + 14 }
    guard let wall = walls.max(by: { $0.across < $1.across }) else { return nil }
    let over = CGRect(x: rule.lo, y: rule.far + 7, width: rule.length, height: 20)
    let words = phraseBands.touching(over).filter { $0.baseline > rule.far + 7 }
    guard let first = words.map(\.rect.minX).min(), (0...16).contains(first - wall.far) else { return nil }
    return wall.far
  }

  /// `Phone: 555 0100` standing on a line whose other half is still free.
  private func isAnswered(_ text: String) -> Bool {
    guard let colon = text.firstIndex(of: ":"), text[..<colon].filter(\.isLetter).count >= 2 else { return false }
    let answer = text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    return answer.count >= 2 && !answer.hasPrefix("(") && !judge(answer).isClear
  }

  /// Words over a line that are larger than the text around them, or that have text right below the line.
  private func isHeading(_ words: [Word], over rule: Rule) -> Bool {
    if words.map(\.size).median > textSize * 1.1 { return true }
    let below = CGRect(x: rule.lo, y: rule.near - textSize * 2.4, width: rule.length, height: textSize * 2)
    return phraseBands.touching(below).contains {
      $0.baseline < rule.near - 2 && abs($0.rect.minX - rule.lo) < 4 && $0.rect.width > rule.length * 0.6
    }
  }

  /// Whether the line below a rule goes on with something else than the next question.
  private func leadsToText(_ rule: Rule) -> Bool {
    let below = CGRect(x: rule.lo - 4, y: rule.near - textSize * 3, width: 12, height: textSize * 3)
    let next = phraseBands.touching(below).filter { $0.baseline < rule.near - 2 && abs($0.rect.minX - rule.lo) < 5 }
      .max { $0.baseline < $1.baseline }
    guard let next else { return false }
    // The name of the next line has that line beside or below it.
    let beside = CGRect(
      x: next.rect.minX, y: next.baseline - next.size * 1.2, width: next.rect.width + 40, height: next.size * 1.6)
    let hasLine = levelBands.touching(beside).contains { $0.length > 30 && $0.far < rule.near - 2 }
    return !hasLine && !judge(next.text).isClear
  }

  private func hasRoom(above rule: Rule, from lo: CGFloat) -> Bool {
    let inset = min(2, (rule.hi - lo) * 0.1)
    let area = CGRect(x: lo + inset, y: rule.far + 1, width: rule.hi - lo - inset * 2, height: 6)
    return picture.isEmpty(area, allowing: isScan ? 0.05 : 0.03) && !isCovered(area)
  }

  /// The words right behind a line.
  private func words(behind rule: Rule) -> Phrase? {
    phraseBands.touching(CGRect(x: rule.hi - 1, y: rule.near - 1, width: 40, height: 6))
      .filter { $0.rect.minX >= rule.hi - 2 && abs($0.baseline - rule.near) < 4 }
      .min { $0.rect.minX < $1.rect.minX }
  }

  /// Whether there is another line behind some words, which then belong to that one.
  private func isName(_ words: Phrase, ofLineBehind rule: Rule) -> Bool {
    let next = CGRect(x: words.rect.maxX - 1, y: rule.near - 2, width: 60, height: 5)
    return levelBands.touching(next).contains { $0.lo > words.rect.maxX - 2 }
  }

  /// Dots that lead the eye to a page number, an amount or a name that is already there.
  private func isLeader(_ rule: Rule) -> Bool {
    let ahead = CGRect(x: rule.hi + 1, y: rule.near, width: 45, height: 3)
    if closedBoxes.touching(ahead).contains(where: { $0.minX > rule.hi && $0.height < 40 }) { return true }
    guard let after = words(behind: rule), let word = after.words.first, !word.text.hasPrefix("(") else { return false }
    if word.text.contains(where: \.isNumber) || word.text.allSatisfy({ "ivxlcIVXLC".contains($0) }) { return true }
    if Self.isUnit(after.text) { return false }
    // `my child ........ may take part.` is a sentence with a gap in it.
    if after.text.first?.isLowercase == true, after.text.last.map({ ".,;".contains($0) }) == true { return false }
    // Words on both sides belong together, unless the second ones name the next blank.
    let before = phraseBands.touching(CGRect(x: rule.lo - 14, y: rule.near - 1, width: 14, height: 6))
    guard before.contains(where: { $0.rect.maxX <= rule.lo + 2 && abs($0.baseline - rule.near) < 4 }) else {
      return false
    }
    return !isName(after, ofLineBehind: rule)
  }

  private func leadsToNumber(_ rule: Rule) -> Bool {
    guard let after = words(behind: rule), after.words[0].text.first?.isNumber == true else { return false }
    return !isName(after, ofLineBehind: rule)
  }

  /// Something is printed where the line ends, though it wasn't read.
  private func leadsToInk(_ rule: Rule) -> Bool {
    let end = CGRect(x: rule.hi + 3, y: rule.near, width: 18, height: 8)
    guard wordBands.touching(end).isEmpty, let ink = picture.look(at: end)?.ink else { return false }
    return (0.05...0.6).contains(ink)
  }

  /// What an amount is counted in. It stands right behind the blank, or in front of it.
  static func isUnit(_ text: String) -> Bool {
    let plain = Asking.plain(text).trimmingCharacters(in: CharacterSet(charactersIn: " .,:()/-*"))
    return units.contains(plain)
  }

  private static let units: Set<String> = [
    "$", "€", "£", "¥", "%", "eur", "euro", "euros", "usd", "gbp", "chf", "dollar", "dollars", "pounds", "kr", "sek",
    "nok",
    "dkk", "pln", "zl", "lei", "ft", "kc", "fr", "kg", "g", "lb", "lbs", "oz", "cm", "mm", "m", "km", "m2", "m²", "qm",
    "in",
    "inches", "feet", "miles", "l", "ml", "kwh", "m3", "m³", "h", "hr", "hrs", "hours", "hour", "min", "minutes",
    "days", "day",
    "weeks", "months", "years", "year", "uhr", "stunden", "std", "tage", "tagen", "monate", "jahre", "jahren", "heures",
    "jours",
    "mois", "ans", "horas", "dias", "meses", "anos", "ore", "giorni", "mesi", "anni", "uur", "dagen", "jaar", "stuck",
    "st", "pcs",
    "am", "pm", "a.m", "p.m", "°c", "°f", "bpm", "mg",
  ]

  /// A short level stroke in a signature or a drawing, which goes on in a curve.
  func isStroke(_ rule: Rule) -> Bool {
    guard rule.length < 60 else { return false }
    if isScan {
      // Nothing is drawn on a scan, but there is ink all around such a stroke, and the line that is signed below it.
      let below = CGRect(x: rule.lo, y: rule.near - 45, width: rule.length, height: 41)
      let isOverLine = levelBands.touching(below).contains {
        $0.length > rule.length * 1.8 && $0.lo < rule.lo + 4 && $0.hi > rule.hi - 4
      }
      let ink = picture.look(at: rule.levelRect().insetBy(dx: -8, dy: -8))?.ink ?? 0
      let printed = wordBands.touching(rule.levelRect().insetBy(dx: -8, dy: -8)).contains { $0.text.count > 2 }
      return isOverLine && !printed && ink > 0.1
    }
    return drawings.touching(rule.levelRect().insetBy(dx: -1.5, dy: -1.5)).contains { $0.height >= 8 }
  }

  /// Graph axes meet an upright line in a corner and carry bars or numbers, or have numbers beside them.
  private func isAxis(_ rule: Rule) -> Bool {
    let corner = [rule.lo, rule.hi].contains { x in
      uprightBands.touching(CGRect(x: x - 2, y: rule.near - 2, width: 4, height: rule.thickness + 4)).contains {
        $0.length >= 30 && $0.lo > rule.near - 4
      }
    }
    let onTop = CGRect(x: rule.lo, y: rule.far - 1, width: rule.length, height: 2)
    let bars = fillBands.touching(onTop).filter { abs($0.minY - rule.across) < 2 && $0.width < rule.length * 0.5 }
    if bars.count >= 3 { return true }
    let below = wordBands.touching(CGRect(x: rule.lo - 6, y: rule.near - 16, width: rule.length + 12, height: 14))
    let marks = below.filter { $0.rect.maxY < rule.near + 1 }
    let numbers = marks.filter { $0.text.contains(where: \.isNumber) && $0.text.count <= 6 }
    let names = phraseBands.touching(CGRect(x: rule.lo - 6, y: rule.near - 16, width: rule.length + 12, height: 14))
      .filter { $0.rect.maxY < rule.near + 1 && $0.rect.width < rule.length * 0.3 }
    if numbers.count >= 4 || corner && (bars.count >= 1 || names.count >= 4 || numbers.count >= 2) { return true }
    if corner,
      drawings.touching(CGRect(x: rule.lo, y: rule.far, width: rule.length, height: 60)).contains(where: {
        $0.width > rule.length * 0.3
      })
    {
      return true
    }
    // `1.` and `2)` number the lines of a list. A plain 20 beside a line is a scale, and those are long.
    guard rule.length > 90 else { return false }
    let before = phraseBands.touching(CGRect(x: rule.lo - 24, y: rule.near - 5, width: 23, height: 10))
      .filter { $0.rect.maxX <= rule.lo + 1 && abs($0.rect.midY - rule.across) < 5 }
      .max { $0.rect.maxX < $1.rect.maxX }
    guard let before, before.text.contains(where: \.isNumber) else { return false }
    return before.text.allSatisfy { $0.isNumber || ".,%$€£-–".contains($0) } && !before.text.hasSuffix(".")
      && !isListNumber(before)
  }

  /// A number that goes up by one from line to line. The numbers on a scale go down the page the other way.
  func isListNumber(_ phrase: Phrase) -> Bool {
    guard let number = Int(phrase.text), number < 100 else { return false }
    let column = CGRect(x: phrase.rect.minX - 8, y: phrase.rect.minY - 60, width: 24, height: phrase.rect.height + 120)
    return phraseBands.touching(column).contains { other in
      guard let next = Int(other.text.filter { $0 != "." && $0 != ")" }) else { return false }
      return next == number + 1 && other.baseline < phrase.baseline - 8
        || next == number - 1 && other.baseline > phrase.baseline + 8
    }
  }

  /// Lines above and below rows of a table that has no upright lines.
  private func isTableRule(_ rule: Rule) -> Bool {
    let reach: CGFloat = 46
    let twins = levelBands.touching(
      CGRect(x: rule.lo, y: rule.near - reach, width: rule.length, height: reach * 2)
    ).filter { abs($0.lo - rule.lo) < 3 && abs($0.hi - rule.hi) < 3 && abs($0.across - rule.across) > 8 }
    for twin in twins {
      let low = min(twin.far, rule.far)
      let high = max(twin.near, rule.near)
      let between = phraseBands.touching(CGRect(x: rule.lo, y: low, width: rule.length, height: high - low)).filter {
        $0.baseline > low - 1 && $0.baseline < high && $0.rect.midX > rule.lo && $0.rect.midX < rule.hi
      }
      let starts = Set(between.map { Int(($0.rect.minX / 8).rounded()) })
      let reachesRight = between.contains { $0.rect.maxX > rule.lo + rule.length * 0.7 }
      if starts.count >= 3, reachesRight { return true }
      if starts.count == 2, reachesRight, rule.length > contentWidth * 0.6,
        !between.contains(where: { $0.text.hasSuffix(":") })
      {
        return true
      }
    }
    return false
  }

  // MARK: - Several lines that belong together

  private func stacked(_ places: [Place]) throws -> [Candidate] {
    var found: [Candidate] = []
    var used = Set<Int>()
    for start in places.indices where !used.contains(start) {
      try watch.check()
      used.insert(start)
      var stack = [start]
      var pitch: CGFloat?
      for next in places.indices.dropFirst(start + 1) where !used.contains(next) {
        guard let last = stack.last.map({ places[$0] }) else { break }
        let place = places[next]
        let drop = last.rule.far - place.rule.far
        guard drop > 8 else { continue }
        if drop > 46 { break }
        // Only the first line may start further in, after its label.
        let startsTogether =
          abs(place.rule.lo - last.rule.lo) < 4 || (stack.count == 1 && startsBelowLabel(place, of: last))
        guard abs(place.hi - last.hi) < 5, startsTogether, place.ownLabel == nil,
          place.rule.source == last.rule.source, pitch.map({ abs($0 - drop) < max(2, $0 * 0.12) }) ?? (drop >= 11),
          isBare(between: last, and: place), !hasLabelBeside(place)
        else { continue }
        stack.append(next)
        pitch = pitch ?? drop
      }
      for index in stack { used.insert(index) }
      found.append(candidate(stack.map { places[$0] }, pitch: pitch))
    }
    return found
  }

  /// `Reason: ____` and below it a line that starts where the word `Reason` does.
  private func startsBelowLabel(_ lower: Place, of upper: Place) -> Bool {
    guard lower.rule.lo < upper.lo else { return false }
    if let own = upper.ownLabel { return abs(own.rect.minX - lower.rule.lo) < 12 }
    let row = CGRect(x: lower.rule.lo - 12, y: upper.rule.far, width: upper.lo - lower.rule.lo + 12, height: 6)
    let label = phraseBands.touching(row).filter {
      $0.rect.maxX <= upper.lo + 3 && abs($0.baseline - upper.rule.far) < 6
    }
    .max { $0.rect.maxX < $1.rect.maxX }
    return label.map { abs($0.rect.minX - lower.rule.lo) < 24 } ?? false
  }

  private func isBare(between upper: Place, and lower: Place) -> Bool {
    let area = CGRect(
      x: lower.lo, y: lower.rule.far + 0.5, width: lower.hi - lower.lo, height: upper.rule.near - lower.rule.far - 1)
    guard area.height > 0 else { return false }
    return wordBands.touching(area).allSatisfy { $0.rect.midY > upper.rule.near || $0.rect.midY < lower.rule.far }
  }

  private func hasLabelBeside(_ place: Place) -> Bool {
    // `________ (name of witness)`
    let after = phraseBands.touching(CGRect(x: place.hi, y: place.rule.near - 1, width: 22, height: 8))
    if after.contains(where: { $0.rect.minX >= place.hi - 2 && abs($0.baseline - place.rule.far) < 5 }) { return true }
    // On a scan the words in front of a line may be there without having been read.
    if isScan, let ink = picture.look(at: CGRect(x: place.lo - 22, y: place.rule.far + 1, width: 18, height: 6))?.ink,
      (0.06...0.5).contains(ink)
    {
      return true
    }
    let row = CGRect(x: place.lo - 240, y: place.rule.near - 3, width: 239, height: 15)
    guard
      let label = phraseBands.touching(row).filter({
        $0.rect.maxX <= place.lo + 2 && (-5...($0.isRunning ? 5 : 13)).contains($0.baseline - place.rule.far)
      })
      .max(by: { $0.rect.maxX < $1.rect.maxX })
    else { return false }
    let between = CGRect(
      x: label.rect.maxX + 1, y: place.rule.far, width: max(0, place.lo - label.rect.maxX - 2), height: 2)
    return between.width < 4 || levelBands.touching(between).isEmpty && !hasWall(in: between)
  }

  /// A colon can look like a very short upright line, so only longer ones count.
  func hasWall(in area: CGRect) -> Bool { uprightBands.touching(area).contains { $0.length >= 8 } }

  private func candidate(_ stack: [Place], pitch: CGFloat?) -> Candidate {
    let origin: Candidate.Origin =
      switch stack[0].rule.source {
      case .underscores: .underscores
      case .dots: .dots
      case .drawn, .scanned, .edge: .line
      }
    let lines = stack.map { place in
      Candidate.Line(lo: place.lo, hi: place.hi, y: place.rule.far, slope: place.rule.slope)
    }
    let first = stack[0]
    let height = min(first.clear, max(14, min(24, pitch ?? 24)))
    var rect = CGRect(x: first.lo, y: first.rule.far, width: first.hi - first.lo, height: height)
    for place in stack.dropFirst() {
      rect = rect.union(CGRect(x: place.lo, y: place.rule.far, width: place.hi - place.lo, height: 1))
    }
    let free = min(stack.map(\.clear).min() ?? first.clear, pitch ?? .infinity)
    let size = min(12, max(6.5, free * 0.72))
    var sureness = first.sureness
    if stack.count >= 3 { sureness.add("several lines alike", first.isTyped ? 0.6 : 1.6) }
    if stack.count == 2 { sureness.add("two lines alike", first.isTyped ? 0.3 : 0.6) }
    var found = Candidate(
      kind: stack.count > 1 ? .block : .line, rect: rect, lines: lines, isRuled: true, size: size,
      label: first.ownLabel, origin: origin, sureness: sureness)
    found.thickness = first.rule.thickness
    found.row = first.row
    return found
  }

  /// `__/__/____` and `(___) ___-____` are one answer in several parts.
  private func joinedAcrossMarks(_ lines: [Candidate]) -> [Candidate] {
    var kept: [Candidate] = []
    var parts: [Candidate] = []
    func finish() {
      if parts.count >= 2, parts.count <= 4, let first = parts.first, let last = parts.last {
        var whole = first
        whole.rect = parts.reduce(CGRect.null) { $0.union($1.rect) }
        whole.groups = parts.map { [$0.rect] }
        whole.lines = [.init(lo: first.rect.minX, hi: last.rect.maxX, y: first.lines[0].y, slope: first.lines[0].slope)]
        whole.size = parts.map(\.size).min() ?? first.size
        whole.sureness.raise("parts of a date or a number", to: 1.5)
        kept.append(whole)
      } else {
        kept += parts
      }
      parts = []
    }
    let single = lines.filter { $0.lines.count == 1 && $0.rect.width <= 90 }
      .sorted { ($0.rect.minY.rounded(), $0.rect.minX) < ($1.rect.minY.rounded(), $1.rect.minX) }
    kept += lines.filter { !($0.lines.count == 1 && $0.rect.width <= 90) }
    for line in single {
      if let last = parts.last, abs(last.rect.minY - line.rect.minY) < 1, line.rect.minX - last.rect.maxX < 14,
        hasMark(between: last.rect, and: line.rect)
      {
        parts.append(line)
      } else {
        finish()
        parts = [line]
      }
    }
    finish()
    return kept
  }

  private func hasMark(between left: CGRect, and right: CGRect) -> Bool {
    let gap = CGRect(x: left.maxX - 1, y: left.minY, width: max(2, right.minX - left.maxX + 2), height: 8)
    let found = wordBands.touching(gap).filter { gap.contains($0.rect.middle) }
    // A slash on a scan is seldom read as a word, but there is something.
    if isScan, found.isEmpty {
      return (picture.look(at: gap.insetBy(dx: 1.5, dy: 1))?.ink).map { (0.03...0.4).contains($0) } ?? false
    }
    return !found.isEmpty && found.allSatisfy { $0.text.allSatisfy { "/-.–()".contains($0) } }
  }
}
