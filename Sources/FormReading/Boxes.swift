import CoreGraphics
import Foundation

// Tick boxes, boxes to write in and the cells of tables.
extension BlankFinder {
  // MARK: - Tick boxes

  func ticks(from boxes: inout [Box]) throws -> [Candidate] {
    var found: [Candidate] = []
    let sizes = Dictionary(grouping: boxes.compactMap(\.group)) { $0 }.mapValues(\.count)
    let walls = Bands(boxes.map(\.rect)) { $0 }
    for index in boxes.indices where !boxes[index].isUsed && boxes[index].words.isEmpty && boxes[index].isClear {
      if index.isMultiple(of: 16) { try watch.check() }
      let rect = boxes[index].rect
      let least: CGFloat = boxes[index].shape == .circle ? 6 : 5
      guard rect.width >= least, rect.height >= least, rect.width <= 40, rect.height <= 40,
        (0.8...1.25).contains(rect.width / rect.height), !holdsSomething(rect),
        max(rect.width, rect.height) <= 22
          || isLargeTick(rect, isRound: boxes[index].shape == .circle, others: walls)
      else { continue }
      // A pale square without an outline is the key of a graph, and so is one that has a dark one like it beside it.
      // The dates on a line are beads on a string.
      if isKey(rect) || isOnString(rect) { continue }
      if boxes[index].isShaded, (picture.look(at: rect.insetBy(dx: 1, dy: 1))?.ground ?? 0) < 245 { continue }
      // Brackets with nothing between them also turn up in programs and explanations.
      var sureness = boxes[index].isTyped ? Sureness("typed brackets", -0.4) : Sureness("small square or circle", 0.2)
      var isInGrid = false
      if boxes[index].group.flatMap({ sizes[$0] }).map({ $0 > 2 }) == true {
        let sharing = sharedWalls(of: rect, others: walls)
        isInGrid = sharing.level && sharing.upright
        if isInGrid {
          sureness.add("one of the squares of a grid", -3)
        } else if sharing.level || sharing.upright {
          sureness.add("wall to wall with others", -0.6)
        }
      }
      boxes[index].isUsed = true
      let size = min(rect.width, rect.height) * 1.05
      var blank = Candidate(
        kind: .tick, rect: rect,
        lines: [.init(lo: rect.minX, hi: rect.maxX, y: rect.midY - size * 0.36)], size: size, origin: .tick,
        sureness: sureness)
      blank.isInGrid = isInGrid
      found.append(blank)
    }
    return found
  }

  /// Whether the lines of a small square run on past it along and down the page, as those of a grid do, or squares of
  /// its size stand wall to wall with it.
  private func sharedWalls(of rect: CGRect, others: Bands<CGRect>) -> (level: Bool, upright: Bool) {
    func hasNeighbour(_ x: CGFloat, _ y: CGFloat) -> Bool {
      let middle = CGPoint(x: rect.midX + x * (rect.width / 2 + 3), y: rect.midY + y * (rect.height / 2 + 3))
      return others.touching(CGRect(origin: middle, size: .zero)).contains {
        abs($0.height - rect.height) < 1.5 && abs($0.width - rect.width) < 1.5
      }
    }
    let isLong = [rect.maxY - 1, rect.minY - 2].contains { y in
      levelBands.touching(CGRect(x: rect.midX, y: y, width: 0.1, height: 3)).contains { $0.length > rect.width * 1.9 }
    }
    let isTall = [rect.minX - 2, rect.maxX - 1].contains { x in
      uprightBands.touching(CGRect(x: x, y: rect.midY, width: 3, height: 0.1)).contains {
        $0.length > rect.height * 1.9
      }
    }
    return (isLong || hasNeighbour(-1, 0) || hasNeighbour(1, 0), isTall || hasNeighbour(0, -1) || hasNeighbour(0, 1))
  }

  /// In large print the boxes to tick are large too. They have words of about their own height beside them.
  private func isLargeTick(_ rect: CGRect, isRound: Bool, others: Bands<CGRect>) -> Bool {
    guard (0.9...1.1).contains(rect.width / rect.height) else { return false }
    // Nobody writes inside a circle, so several large ones below or beside each other are there to be ticked.
    if isRound {
      let around = CGRect(x: rect.minX - 2, y: rect.minY - 200, width: rect.width + 4, height: 400 + rect.height)
        .union(CGRect(x: rect.minX - 200, y: rect.minY - 2, width: 400 + rect.width, height: rect.height + 4))
      return others.touching(around).contains {
        $0 != rect && abs($0.width - rect.width) < 1 && abs($0.height - rect.height) < 1
          && (abs($0.midX - rect.midX) < 2 || abs($0.midY - rect.midY) < 2)
      }
    }
    let beside = CGRect(x: rect.minX - 16, y: rect.midY - 2, width: rect.width + 32, height: 4)
    return phraseBands.touching(beside).contains {
      ($0.rect.minX >= rect.maxX - 1 || $0.rect.maxX <= rect.minX + 1) && $0.size >= rect.height * 0.45
        && !$0.text.hasSuffix(":") && abs($0.rect.midY - rect.midY) < rect.height * 0.35
    }
  }

  /// Whether something smaller was drawn inside a box.
  private func holdsSomething(_ rect: CGRect) -> Bool {
    let inside = rect.insetBy(dx: 1.5, dy: 1.5)
    guard inside.width > 0, inside.height > 0 else { return false }
    // Browsers paint the inside of a round button white before they draw it.
    return drawings.touching(inside).contains {
      inside.contains($0.middle) && $0.width < rect.width * 1.2 && !$0.contains(inside)
    }
  }

  /// Whether a line runs up to a small box or circle from outside, halfway up.
  private func isOnString(_ rect: CGRect) -> Bool {
    let middle = CGRect(x: rect.minX - 3, y: rect.midY - 1.5, width: rect.width + 6, height: 3)
    return levelBands.touching(middle).contains { $0.length > 24 && abs($0.across - rect.midY) < 2 }
  }

  /// Whether a small box only explains a chart or a map: in line with it stands a sign of the same size that is dark, or
  /// has another shape, with words as close behind it. A box with a tick in it has an outline like the others.
  private func isKey(_ rect: CGRect) -> Bool {
    func words(behind sign: CGRect) -> Phrase? {
      phraseBands.touching(CGRect(x: sign.maxX, y: sign.midY - 1, width: 16, height: 2))
        .filter { $0.rect.minX >= sign.maxX - 1 && $0.text.contains(where: \.isLetter) }
        .min { $0.rect.minX < $1.rect.minX }
    }
    guard let own = words(behind: rect) else { return false }
    let gap = own.rect.minX - rect.maxX
    let rise = own.rect.midY - rect.midY
    let row = CGRect(x: rect.minX - 300, y: rect.midY - 2, width: rect.width + 600, height: 4)
    let column = CGRect(x: rect.midX - 2, y: rect.minY - 90, width: rect.width + 24, height: rect.height + 180)
    let places = (phraseBands.touching(row) + phraseBands.touching(column)).map { other in
      CGRect(
        x: other.rect.minX - gap - rect.width, y: other.rect.midY - rise - rect.height / 2, width: rect.width,
        height: rect.height)
    }.filter { other in
      (abs(other.midX - rect.midX) < 2.5 || abs(other.midY - rect.midY) < 2.5)
        && hypot(other.midX - rect.midX, other.midY - rect.midY) > rect.height
    }
    return places.contains { place in
      guard let look = picture.look(at: place.insetBy(dx: rect.width * 0.25, dy: rect.height * 0.25)) else {
        return false
      }
      // Dark all over, with paper around it.
      if look.ground < palest - 10, look.ink < 0.15 {
        let around = [place.minX - 3, place.maxX + 1.5].map {
          CGRect(x: $0, y: place.minY, width: 1.5, height: rect.height)
        }
        return around.allSatisfy { (picture.look(at: $0)?.ground ?? 0) > look.ground + 25 }
          && !drawings.touching(place.insetBy(dx: 1, dy: 1)).contains {
            place.contains($0) && $0.width < rect.width * 0.8
          }
      }
      let isOutlined = frameBands.touching(place).contains {
        abs($0.midX - place.midX) < 2 && abs($0.width - rect.width) < 3
      }
      return !isScan && !isOutlined
        && drawings.touching(place).contains {
          abs($0.width - rect.width) < 2.2 && abs($0.height - rect.height) < 2.2 && abs($0.midX - place.midX) < 2
            && look.ink > 0.02
        }
    }
  }

  // MARK: - Room to write

  /// Where lines of writing go in an empty area.
  func writing(in area: CGRect) -> (kind: Blank.Kind, lines: [Candidate.Line], size: CGFloat) {
    let side = min(4, area.width * 0.08)
    // Two lines of ordinary writing need a little more than this.
    if area.height < 41 {
      let size = min(12, max(5, area.height * 0.62))
      let y = area.midY - size * 0.36
      return (.line, [.init(lo: area.minX + side, hi: area.maxX - side, y: y)], size)
    }
    let size: CGFloat = 11
    let pitch = size * 1.5
    let count = max(1, min(80, Int((area.height - size * 0.7) / pitch)))
    let lines = (0..<count).map { line in
      Candidate.Line(lo: area.minX + side, hi: area.maxX - side, y: area.maxY - size * 1.2 - CGFloat(line) * pitch)
    }
    return (.block, lines, size)
  }

  struct Room {
    var area: CGRect
    var label: Label
    var side: Blank.Side
    var asking: Asking
    var sureness: Sureness
    /// What was asked for is already there, in larger print.
    var isAnswered = false
  }

  /// The free part of a box that has its own label inside, such as `Last name` in small print at the top.
  func room(in box: Box) -> Room? {
    guard !box.words.isEmpty, box.words.count <= 24 else { return nil }
    let cell = box.rect
    var lines = PageText.lines(box.words)
    let taken = lines.reduce(CGRect.null) { $0.union($1.rect) }
    // `5` in a column of its own only counts the question that stands behind it.
    if lines.count > 1, Self.isQuestionNumber(lines[0].text), abs(lines[0].baseline - lines[1].baseline) < 2 {
      lines.removeFirst()
    }
    guard let first = lines.first else { return nil }
    let text = lines.map(\.text).joined(separator: " ")
    let label = Label(text: text, side: .inside, rect: taken, size: first.size)
    guard text.count <= Limits.labelLength, text.filter(\.isLetter).count >= 2, first.size <= max(13, textSize * 1.3)
    else { return nil }

    var asking = judge(text)
    var isAnswered = false
    var sureness = Sureness("box with words in it", -0.4)
    if first.size <= max(8, textSize * 0.82) { sureness.add("words in small print", 0.5) }
    if first.size > textSize * 1.25 { sureness.add("words in large print", -1) }
    if text.first?.isLowercase == true { sureness.add("no capital at the start", -1) }
    // Entries are set like the rest of the text, names of boxes smaller.
    if first.size > textSize * 0.82, !asking.isClear { sureness.add("could be an entry", -0.6) }
    if Signatory.isPerson(text) { sureness.add("only someone's name", -1) }
    if let last = lines.last, lines.count > 1 {
      // A second line goes on where the first had to stop. A shorter one starts something new: an answer or a list.
      let isWrapped = cell.maxX - first.rect.maxX < max(24, last.words[0].rect.width + 8)
      let isTranslation =
        lines.count == 2 && first.size < textSize * 0.95 && judge(first.text).isClear && judge(last.text).isClear
      if let sign = lines.first(where: { heard.purpose(of: $0.text) == .signature }) {
        // `For the tenant` and below it `Name and signature`: who signs, and that they do.
        asking = judge(sign.text)
      } else if last.size > first.size * 1.2 {
        sureness.add("an answer in larger print", -3)
        isAnswered = true
      } else if !isWrapped, !isTranslation {
        asking = judge(first.text)
        sureness.add("a list of things", judge(last.text).weight < 0 ? -2.5 : -1.2)
      }
    }
    if Self.isReserved(text) { sureness.add("someone else fills this in", -5) }

    // Accents and tails reach past the letters, so a little of the line box still counts as free.
    let below = CGRect(
      x: cell.minX, y: cell.minY, width: cell.width, height: taken.minY + first.rect.height * 0.12 - cell.minY)
    let topGap = cell.maxY - taken.maxY
    let isAtLeft = taken.minX - cell.minX < max(12, cell.width * 0.12)
    if below.height >= 9, below.height >= first.size * 1.05, topGap <= max(6, below.height * 0.5), isAtLeft,
      lines.count <= 4, isFree(below)
    {
      return Room(area: below, label: label, side: .below, asking: asking, sureness: sureness, isAnswered: isAnswered)
    }
    // Small print in the middle at the top, or at the bottom, only means the same if it asks for something.
    let isSmall = first.size <= max(8, textSize * 0.82)
    let isInMiddle = abs(taken.midX - cell.midX) < cell.width * 0.08
    if isSmall, asking.isClear, lines.count <= 2 {
      if isInMiddle, topGap <= 5, below.height >= 12, isFree(below) {
        return Room(area: below, label: label, side: .below, asking: asking, sureness: sureness, isAnswered: isAnswered)
      }
      let above = CGRect(x: cell.minX, y: taken.maxY, width: cell.width, height: cell.maxY - taken.maxY)
      if isInMiddle || isAtLeft, taken.minY - cell.minY <= 5, above.height >= 12, isFree(above) {
        return Room(area: above, label: label, side: .above, asking: asking, sureness: sureness, isAnswered: isAnswered)
      }
    }
    let right = CGRect(
      x: taken.maxX + 3, y: cell.minY, width: cell.maxX - taken.maxX - 3, height: cell.height)
    let isOneRow = lines.allSatisfy { abs($0.baseline - first.baseline) < first.rect.height * 0.4 }
    if isOneRow, isAtLeft, right.width >= 36, right.width >= cell.width * 0.35, cell.height <= 60, isFree(right) {
      if !text.hasSuffix(":"), !text.hasSuffix("?") {
        sureness.add("no colon", right.width >= cell.width * 0.5 ? -0.3 : -1)
        if isBand(cell) { sureness.add("heading of a section", -3.5) }
      }
      return Room(area: right, label: label, side: .right, asking: asking, sureness: sureness, isAnswered: isAnswered)
    }
    return nil
  }

  /// Whether a box with words in it only says what comes below: it is tinted, or stands on a taller one that holds
  /// the rest.
  private func isBand(_ cell: CGRect) -> Bool {
    let edge = CGRect(
      x: cell.maxX - min(20, cell.width * 0.1) - 2, y: cell.minY + 2, width: min(20, cell.width * 0.1),
      height: cell.height - 4)
    if let own = picture.look(at: edge)?.ground, own < (isScan ? ScanReader.paperLevel - 12 : 248) {
      let beside = CGRect(x: cell.minX, y: cell.minY - 12, width: cell.width, height: 10)
      if let other = picture.look(at: beside)?.ground, other - own >= 6 { return true }
    }
    return closedBoxes.touching(CGRect(x: cell.midX, y: cell.minY - 4, width: 1, height: 3)).contains { below in
      below.maxY <= cell.minY + 1 && abs(below.width - cell.width) < 4 && below.height > cell.height * 1.8
    }
  }

  /// The free part of a box on a scan whose label, in the top left corner, is there but couldn't be read.
  func roomBelowUnread(in box: Box) -> CGRect? {
    let cell = box.rect
    guard isScan, box.words.isEmpty, !box.isClear, cell.height >= 20, cell.width >= 40 else { return nil }
    let below = CGRect(x: cell.minX, y: cell.minY, width: cell.width, height: cell.height * 0.55)
    let beside = CGRect(x: cell.minX + cell.width * 0.65, y: cell.minY, width: cell.width * 0.35, height: cell.height)
    return isFree(below) && isFree(beside) ? below : nil
  }

  private func isFree(_ area: CGRect) -> Bool {
    let inside = area.insetBy(dx: min(1.6, area.width * 0.1), dy: min(1.6, area.height * 0.12))
    return picture.isEmpty(inside, allowing: isScan ? 0.03 : 0.01) && !isCovered(area)
  }

  /// Space that someone else fills in.
  static func isReserved(_ text: String) -> Bool {
    let plain = Asking.plain(text).replacing("’", with: "'")
    // `County use only` and `For the harbour office only`, whoever it is.
    if plain.contains(/\buse only\b|^for\b.{2,40}\bonly\b|^nur (fur|vom|von|durch)\b/) { return true }
    return [
      "office use", "official use", "internal use", "staff use", "do not write", "leave blank", "amtliche vermerke",
      "amtsgebrauch", "dienstgebrauch", "nicht ausfullen", "wird vom amt", "reserve a l'administration",
      "cadre reserve", "uso interno", "uso oficial", "riservato all'ufficio",
    ].contains { plain.contains($0) }
  }

  // MARK: - Boxes and cells

  func cells(from boxes: [Box]) throws -> [Candidate] {
    var found: [Candidate] = []
    var tables: [Int: [Box]] = [:]
    let everything = Bands(boxes.map(\.rect)) { $0 }
    for box in boxes where !box.isUsed && box.rect.width >= 12 && box.rect.height >= 7 {
      try watch.check()
      let inside = box.rect.insetBy(dx: 1, dy: 1)
      // A box around other boxes or lines is only a frame. What is inside counts. On a scan, bold words
      // can look like short lines.
      let least = isScan ? max(30, min(90, box.rect.width * 0.4)) : 12
      let isFrame =
        everything.touching(box.rect).contains { inside.contains($0) && $0.width >= 5 && $0.height >= 5 }
        || levelBands.touching(inside).contains { $0.length >= least && inside.contains($0.levelRect()) }
      if isFrame {
        guard let group = box.group, box.rect.height < 80, box.rect.area < page.area * 0.1 else { continue }
        let parts = everything.touching(box.rect).filter { inside.contains($0) }
        guard !parts.isEmpty, parts.count <= 8, parts.allSatisfy({ max($0.width, $0.height) <= 24 }) else { continue }
        var cell = box
        cell.holdsTicks = true
        tables[group, default: []].append(cell)
        continue
      }
      if let group = box.group { tables[group, default: []].append(box) } else { found += single(box) }
    }
    for (group, table) in tables.sorted(by: { ($0.value.first?.rect.minY ?? 0) < ($1.value.first?.rect.minY ?? 0) }) {
      if table.count == 1 { found += single(table[0]) } else { found += try self.table(table, group: group) }
    }
    return found
  }

  private func single(_ box: Box) -> [Candidate] {
    let rect = box.rect
    guard rect.width >= 20, rect.height >= 9, rect.width >= rect.height * 0.7, rect.area < page.area * 0.6 else {
      return []
    }
    if box.words.isEmpty {
      if !box.isClear {
        guard let room = roomBelowUnread(in: box) else { return [] }
        var blank = candidate(in: room, label: nil, .room, Sureness("box with words nobody could read", -0.4))
        blank.hasUnreadLabel = true
        return [blank]
      }
      var sureness = Sureness("empty box", box.isShaded ? 0.1 : 0.3)
      if box.rest != nil { sureness.add("a unit in it", 1) }
      var blank = candidate(in: box.rest ?? rect, label: nil, .box, sureness)
      blank.frame = rect
      if box.isShaded, blank.kind == .line, let y = lineBelow(rect) {
        blank.lines[0].y = y
        blank.isRuled = true
      }
      return [blank]
    }
    guard let room = room(in: box) else { return placesToSign(in: box) }
    return isOverSquares(rect) ? [] : [candidate(in: room)]
  }

  /// `Social security number` in a frame that stands on the squares for it: there the place is below.
  func isOverSquares(_ rect: CGRect) -> Bool {
    candidates.contains {
      $0.origin == .squares && (-2...8).contains(rect.minY - $0.rect.maxY) && abs($0.rect.minX - rect.minX) < 4
        && abs($0.rect.maxX - rect.maxX) < 4
    }
  }

  /// `Signature of / U.S. person ________ Date ________` in one wide cell, with nothing but the line under both. Only where
  /// one of them asks for a signature and all others ask for something as clearly: in every other cell with several things
  /// in it something is said, not asked.
  func placesToSign(in box: Box) -> [Candidate] {
    let cell = box.rect
    guard (16...60).contains(cell.height), cell.width >= 160, (1...16).contains(box.words.count) else { return [] }
    // Words below each other belong together, and so do words that nearly touch.
    var groups: [[Phrase]] = []
    for line in PageText.lines(box.words).sorted(by: { $0.rect.minX < $1.rect.minX }) {
      if let reach = groups.last?.map(\.rect.maxX).max(), line.rect.minX < reach + 12 {
        groups[groups.count - 1].append(line)
      } else {
        groups.append([line])
      }
    }
    guard groups.count <= 4, let start = groups.first?.map(\.rect.minX).min(), start - cell.minX < 12 else { return [] }
    var places: [Candidate] = []
    var isToSign = false
    for (place, group) in groups.enumerated() {
      let lines = group.sorted { $0.baseline > $1.baseline }
      let text = lines.map(\.text).joined(separator: " ")
      let taken = lines.reduce(CGRect.null) { $0.union($1.rect) }
      let end = place + 1 < groups.count ? (groups[place + 1].map(\.rect.minX).min() ?? cell.maxX) - 4 : cell.maxX
      let area = CGRect(x: taken.maxX + 3, y: cell.minY, width: end - taken.maxX - 3, height: cell.height)
      guard lines.count <= 3, let purpose = heard.purpose(of: text), area.width >= (purpose == .signature ? 90 : 36),
        isFree(area)
      else { return [] }
      if purpose == .signature { isToSign = true }
      var sureness = Sureness("one of the places in a cell to sign in", 0.2)
      sureness.add("what its words ask for", judge(text).weight)
      let label = Label(text: text, side: .inside, rect: taken, size: lines[0].size)
      var blank = candidate(in: area, label: label, .room, sureness)
      // The lower side of the cell is the line to write on.
      blank.kind = .line
      blank.lines = [.init(lo: area.minX, hi: area.maxX, y: cell.minY)]
      blank.isRuled = true
      blank.size = min(12, cell.height * 0.72)
      blank.isNewToSign = purpose == .signature
      places.append(blank)
    }
    return isToSign ? places : []
  }

  /// The upper edge of a line that is drawn along the lower end of a tint and nowhere else around it.
  private func lineBelow(_ tint: CGRect) -> CGFloat? {
    func line(at y: CGFloat) -> Rule? {
      levelBands.touching(CGRect(x: tint.minX, y: y - 2, width: tint.width, height: 4)).first {
        $0.source != .edge && overlap($0.along, tint.minX...tint.maxX) > tint.width * 0.9
      }
    }
    return line(at: tint.maxY) == nil ? line(at: tint.minY)?.far : nil
  }

  func candidate(in room: Room) -> Candidate {
    var sureness = room.sureness
    sureness.add("what its words ask for", room.asking.weight)
    return candidate(in: room.area, label: room.label, .room, sureness)
  }

  func candidate(in area: CGRect, label: Label?, _ origin: Candidate.Origin, _ sureness: Sureness) -> Candidate {
    let writing = writing(in: area)
    return Candidate(
      kind: writing.kind, rect: area, lines: writing.lines, size: writing.size, label: label, origin: origin,
      sureness: sureness)
  }
}
