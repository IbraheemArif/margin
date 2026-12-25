import CoreGraphics
import Foundation

// The cells of tables. A table to fill in and a table that tells something are drawn the same way. Which cells are
// empty gives them away: forms leave whole rows and columns free, and gaps in a list lie here and there.
extension BlankFinder {
  private enum Content {
    case empty, words
    /// Empty apart from boxes to tick.
    case ticks
    /// Drawn in, or on a scan, words nobody could read.
    case marked
  }

  private struct Layout {
    var cells: [Box]
    /// Cells that stand below each other, from the top.
    var columns: [[Int]] = []
    var rows: [[Int]] = []
    var columnOf: [Int]
    var rowOf: [Int]
    var content: [Content]
    /// The first row says what is in each column.
    var hasHeader = false
    /// The first column says what is in each row.
    var hasNames = false
    /// Nothing but headings and names.
    var isBodyFree = false
    var bodyCount = 0
    private(set) var columnIsFree: [Bool] = []
    private(set) var columnIsFull: [Bool] = []
    private(set) var rowIsFree: [Bool] = []
    /// Where the free rows at the end begin, if there are any.
    private(set) var tail: Int?

    init(_ cells: [Box], isScan: Bool) {
      self.cells = cells
      columnOf = [Int](repeating: 0, count: cells.count)
      rowOf = columnOf
      content = cells.map { cell in
        cell.holdsTicks ? .ticks : !cell.words.isEmpty ? .words : cell.isClear ? .empty : .marked
      }
      for index in cells.indices.sorted(by: { cells[$0].rect.maxY > cells[$1].rect.maxY }) {
        let rect = cells[index].rect
        let column = columns.firstIndex { column in
          // On a crooked scan a column leans a little, so the nearest cell says more than the first.
          guard let near = (isScan ? column.last : column.first).map({ cells[$0].rect }) else { return false }
          return abs(near.minX - rect.minX) < 3 && abs(near.maxX - rect.maxX) < 3
        }
        columnOf[index] = column ?? columns.count
        if let column { columns[column].append(index) } else { columns.append([index]) }
        let row = rows.lastIndex { row in
          guard let first = row.first.map({ cells[$0].rect }) else { return false }
          return abs(first.midY - rect.midY) < 4 && abs(first.height - rect.height) < max(4, rect.height * 0.25)
        }
        rowOf[index] = row ?? rows.count
        if let row { rows[row].append(index) } else { rows.append([index]) }
      }
      for row in rows.indices { rows[row].sort { cells[$0].rect.minX < cells[$1].rect.minX } }
      defer { judgeRowsAndColumns() }
      guard let first = rows.first, rows.count > 1 else { return }
      // On a scan, a heading may be there and still not have been read.
      hasHeader = isHeading(first, isScan: isScan)
      let body = rows.dropFirst(hasHeader ? 1 : 0).filter { $0.count > 1 }
      let starts = body.compactMap(\.first)
      hasNames = starts.count >= 2 && starts.count { content[$0] == .words } * 10 >= starts.count * 6
    }

    /// Whether the cells of a row say what is in the cells below them.
    func isHeading(_ row: [Int], isScan: Bool) -> Bool {
      // The numbers of the lines of a form go on in the next row.
      func isCounting(_ index: Int) -> Bool {
        let next = columns[columnOf[index]].drop { $0 != index }.dropFirst().first
        return Int(cells[index].words.first?.text ?? "") != nil
          && next.flatMap { Int(cells[$0].words.first?.text ?? "") } != nil
      }
      let named = row.filter { content[$0] == .words && !isCounting($0) || isScan && content[$0] == .marked }
      guard row.count >= 2, named.count * 10 >= row.count * 6 else { return false }
      // `From: | To: |` are questions of their own.
      let questions = named.count { cells[$0].words.last?.text.hasSuffix(":") == true }
      let above = row.count { index in below(index).contains { content[$0] == .empty || content[$0] == .ticks } }
      return questions * 2 < named.count && above >= 1
    }

    /// The cells that follow below one without a gap.
    private func below(_ index: Int) -> [Int] {
      var found: [Int] = []
      var last = cells[index].rect
      for next in columns[columnOf[index]].drop(while: { $0 != index }).dropFirst() {
        guard last.minY - cells[next].rect.maxY < 5 else { break }
        found.append(next)
        last = cells[next].rect
      }
      return found
    }

    /// The heading a cell stands under. Further down the page another table can have a column at the same place.
    func header(over index: Int) -> Int? {
      guard hasHeader, let first = columns[columnOf[index]].first, rowOf[first] == 0, below(first).contains(index)
      else {
        return nil
      }
      return first
    }

    private mutating func judgeRowsAndColumns() {
      func isEmpty(_ index: Int) -> Bool { content[index] == .empty || content[index] == .ticks }
      let holes = holes()
      // The row with the totals says nothing about the rows above it.
      let closing = rows.lastIndex { row in row.contains { BlankFinder.isTotal(cells[$0]) } }
      let footer = closing.flatMap { $0 * 2 >= rows.count ? $0 : nil } ?? rows.count
      let inBody = cells.indices.filter { !isInHeader($0) && !isName($0) && rowOf[$0] < footer }
      bodyCount = inBody.count
      isBodyFree = inBody.allSatisfy(isEmpty) && holes.columns.isEmpty
      for (place, column) in columns.enumerated() {
        let cells = column.filter { !isInHeader($0) && !isName($0) && rowOf[$0] < footer }
        columnIsFree.append(!cells.isEmpty && cells.allSatisfy(isEmpty) && holes.columns[place] == nil)
        // A column of names counts as full.
        let full = cells.count { !isEmpty($0) } + holes.columns[place, default: 0]
        columnIsFull.append(full * 10 >= (cells.count + holes.columns[place, default: 0]) * 8)
      }
      rowIsFree = rows.enumerated().map { place, row in
        holes.rows[place] == nil && row.filter { !isName($0) }.allSatisfy(isEmpty)
      }
      let first = hasHeader ? 1 : 0
      let last = rowIsFree[..<min(footer, rows.count)].lastIndex(of: false) ?? -1
      if last + 1 < min(footer, rows.count) { tail = max(first, last + 1) }
    }

    /// Places inside the table without a cell, for each column and row. Something printed across the walls hides them.
    private func holes() -> (columns: [Int: Int], rows: [Int: Int]) {
      guard rows.count >= 3, columns.count >= 3, rows.count * columns.count <= 4_000 else { return ([:], [:]) }
      let bands = Bands(cells) { $0.rect }
      var found: (columns: [Int: Int], rows: [Int: Int]) = ([:], [:])
      let wide = columns.indices.filter { columns[$0].count >= 2 }
      for row in rows.indices where rows[row].count >= 2 {
        guard let y = rows[row].first.map({ cells[$0].rect.midY }) else { continue }
        for column in wide {
          guard let x = columns[column].first.map({ cells[$0].rect.midX }) else { continue }
          if bands.touching(CGRect(x: x, y: y, width: 0, height: 0)).isEmpty {
            found.columns[column, default: 0] += 1
            found.rows[row, default: 0] += 1
          }
        }
      }
      return found
    }

    func isInHeader(_ index: Int) -> Bool { hasHeader && rowOf[index] == 0 }
    func isName(_ index: Int) -> Bool { hasNames && rows[rowOf[index]].first == index }
  }

  /// Tables that share a wall hang together as one. Each row of headings starts a table of its own.
  private func tables(in cells: [Box]) -> [[Box]] {
    let whole = Layout(cells, isScan: isScan)
    var rest = Set(cells.indices)
    var parts: [[Box]] = []
    for row in whole.rows where row.count >= 2 {
      let tops = row.filter { index in
        let column = whole.columns[whole.columnOf[index]]
        return column.count >= 2 && column.first == index
      }
      guard tops.count * 10 >= row.count * 6, whole.isHeading(tops, isScan: isScan) else { continue }
      let part = tops.flatMap { whole.columns[whole.columnOf[$0]] }.filter { rest.contains($0) }
      rest.subtract(part)
      parts.append(part.map { cells[$0] })
    }
    return parts + (rest.isEmpty ? [] : [rest.sorted().map { cells[$0] }])
  }

  /// Some tables have no line between their headings and the first row, so those cells look like one, twice as high as
  /// the others. The first column gives it away: there the heading and the name of the row stand below each other.
  private func partedHeadings(_ cells: [Box]) -> [Box] {
    let layout = Layout(cells, isScan: isScan)
    guard let first = layout.rows.first, let corner = first.first, first.count >= 2 else { return cells }
    let heights = layout.rows.dropFirst().filter { $0.count == first.count }.compactMap(\.first).map {
      cells[$0].rect.height
    }
    let (top, height) = (cells[corner].rect, heights.median)
    guard heights.count >= 2, (1.6...2.6).contains(top.height / height) else { return cells }
    let y = top.minY + height
    func isHeading(_ word: Word) -> Bool { word.rect.midY > y }
    let headed = first.dropFirst().filter { cells[$0].words.contains(where: isHeading) }
    guard cells[corner].words.contains(where: { !isHeading($0) }), headed.count * 10 >= (first.count - 1) * 6,
      headed.contains(where: { cells[$0].words.allSatisfy(isHeading) })
    else { return cells }
    return cells.enumerated().flatMap { index, cell in
      guard first.contains(index) else { return [cell] }
      var (upper, lower) = (cell, cell)
      upper.rect = CGRect(x: cell.rect.minX, y: y, width: cell.rect.width, height: cell.rect.maxY - y)
      lower.rect.size.height = height
      upper.words = cell.words.filter(isHeading)
      lower.words = cell.words.filter { !isHeading($0) }
      lower.isClear = hasNoInk(lower.rect.insetBy(dx: 1.4, dy: 1.4)) && !isCovered(lower.rect)
      return [upper, lower]
    }
  }

  func table(_ cells: [Box], group: Int) throws -> [Candidate] {
    let cells = partedHeadings(cells)
    let places = Bands(cells) { $0.rect }
    let rooms = cells.compactMap { room(in: $0) }.count { $0.side != .right }
    // One roomy cell says little. In a form printed as a table, most cells have their label at the top.
    let isRoomy = rooms * 2 >= max(1, cells.count { !$0.words.isEmpty })
    return try tables(in: cells).flatMap { try part($0, of: places, group: group, isRoomy: isRoomy) }
  }

  private func part(_ cells: [Box], of places: Bands<Box>, group: Int, isRoomy: Bool) throws -> [Candidate] {
    let layout = Layout(cells, isScan: isScan)
    // Where nothing at all could be read, several cells have to look alike to count.
    let isAllUnread = cells.count { $0.rect.height <= 60 && roomBelowUnread(in: $0) != nil } >= 2
    let totals = cells.filter(Self.isTotal)
    let filled = layout.content.count { $0 == .words }

    var found: [Candidate] = []
    let own = cells.map { room(in: $0) }
    let answered = own.count { $0?.isAnswered == true }
    let headings = headings(over: layout)
    let isRecord = hasOtherGaps(layout)
    for column in layout.columns {
      let areEntries = holdsEntries(column, of: cells)
      for index in column {
        try watch.check()
        let rect = cells[index].rect
        guard rect.width >= 20, rect.height >= 9, rect.width >= rect.height * 0.5, !cells[index].holdsTicks else {
          continue
        }
        if let room = own[index] {
          let isLabelOnly = room.side == .right && hasEmptyNeighbour(rightOf: rect, in: places)
          // A heading names the cells below it.
          let isHeading = layout.isInHeader(index) && (room.side == .right || !isRoomy)
          if isLabelOnly || isHeading || isOverSquares(rect) { continue }
          // `Sign here` in a narrow cell points to the one beside it, which says whose signature it is.
          let pointsToNext =
            Self.isPointer(room.label.text)
            && cells.indices.contains { other in
              cells[other].rect.width > rect.width && isLevel(cells[other].rect, with: rect)
                && own[other].map { heard.purpose(of: $0.label.text) == .signature && !Self.isPointer($0.label.text) }
                  == true
            }
          if pointsToNext { continue }
          var blank = candidate(in: room)
          if !isRoomy, !room.label.text.hasSuffix(":") {
            blank.sureness.add("few cells have room below their words", -1.2)
          }
          if layout.hasHeader, !isRoomy, layout.rowOf[index] > 0 {
            blank.sureness.add("below the heading of a column", -1.5)
          }
          if room.side == .right, !room.label.text.hasSuffix(":"), areEntries {
            blank.sureness.add("in a column of entries", -2.5)
          }
          if answered * 2 >= own.count(where: { $0 != nil }), !room.isAnswered {
            blank.sureness.add("most cells like it are answered", -1.2)
          }
          blank.table = group
          found.append(blank)
          continue
        }
        let toSign = placesToSign(in: cells[index])
        if !toSign.isEmpty {
          found += toSign.map { place in
            var place = place
            place.table = group
            return place
          }
          continue
        }
        if let room = roomBelowUnread(in: cells[index]), isRoomy || filled == 0 && isAllUnread {
          var blank = candidate(in: room, label: nil, .room, Sureness("cell with words nobody could read", -0.2))
          blank.hasUnreadLabel = true
          blank.table = group
          found.append(blank)
          continue
        }
        // The corner in front of the word `Total` is only left over.
        guard layout.content[index] == .empty, !layout.isInHeader(index),
          !totals.contains(where: { $0.rect.minX > rect.midX && abs($0.rect.midY - rect.midY) < 4 })
        else { continue }
        found.append(emptyCell(index, in: layout, places, headings: headings, isRecord: isRecord, group: group))
      }
    }
    return found
  }

  private static func isPointer(_ text: String) -> Bool {
    let words = Asking.plain(text).split { !$0.isLetter }.map(String.init)
    return (1...3).contains(words.count)
      && words.allSatisfy {
        [
          "sign", "please", "here", "hier", "bitte", "unterschreiben", "signer", "ici", "firme", "firmar", "aqui",
          "qui",
        ].contains($0)
      }
  }

  /// Whether the words in a column are answers instead of questions.
  private func holdsEntries(_ column: [Int], of cells: [Box]) -> Bool {
    let words = column.compactMap { name(cells[$0], side: .inside)?.text }
    return words.count >= 3 && words.count { judge($0).isClear } * 2 < words.count
  }

  /// The words over each column of a table whose first row has no line above it, or stands on it as a darker band. A
  /// title in such a band runs on across the walls of the columns, or stands over one of them only. Without a band
  /// every column has to have a name of its own that is set to match it.
  private func headings(over layout: Layout) -> [Int: Label] {
    guard !layout.hasHeader, let first = layout.rows.first?.first.map({ layout.cells[$0].rect }),
      let paper = picture.look(at: first.insetBy(dx: 2, dy: 2))?.ground
    else { return [:] }
    let band = CGRect(x: content.minX, y: first.maxY + 2, width: content.width, height: 30)
    let words = wordBands.touching(band).filter { $0.baseline > first.maxY }.sorted { $0.rect.minX < $1.rect.minX }
    let isBand = words.contains { word in (picture.look(at: word.rect)?.ground).map { paper - $0 > 12 } == true }
    var found: [Int: Label] = [:]
    let top = layout.columns.enumerated().compactMap { place, column in
      column.first.map { (place, layout.cells[$0].rect) }
    }.filter { abs($0.1.maxY - first.maxY) < 3 }
    for (place, cell) in top {
      let own = words.filter { $0.rect.midX > cell.minX && $0.rect.midX < cell.maxX }
      guard let start = own.first, own.allSatisfy({ abs($0.baseline - words[0].baseline) < 4 }) else { continue }
      let rect = own.reduce(CGRect.null) { $0.union($1.rect) }
      let isSet = rect.minX - cell.minX < 10 || abs(rect.midX - cell.midX) < 6
      let goesOn = words.contains { $0.rect.midX < cell.minX && rect.minX - $0.rect.maxX < start.rect.height * 0.45 }
      if isBand ? goesOn && !isSet : goesOn || !isSet { return [:] }
      found[place] = Label(text: own.map(\.text).joined(separator: " "), side: .above, rect: rect, size: start.size)
    }
    return found.count > 1 && (isBand || found.count == top.count) ? found : [:]
  }

  private func emptyCell(
    _ index: Int, in layout: Layout, _ places: Bands<Box>, headings: [Int: Label], isRecord: Bool, group: Int
  ) -> Candidate {
    let rect = layout.cells[index].rect
    let left = neighbour(leftOf: rect, in: places)
    let beside = left.flatMap { name($0, side: .left) }
    let column = layout.columns[layout.columnOf[index]]
    var isLoose = false
    var label: Label?
    if layout.rows[layout.rowOf[index]].count == 1, layout.rows.count > 1, beside == nil,
      let alone = phraseBeside(rect)
    {
      // `Total | ____ |` hanging from the last column of a table.
      label = Label(text: alone.text, side: .left, rect: alone.rect, size: alone.size)
    } else if let header = layout.header(over: index) {
      label = name(layout.cells[header], side: .above)
      // A column that is only numbered says less than the row.
      if let number = label, number.text.count(where: \.isLetter) < 2 { label = beside ?? label }
    } else if let heading = headings[layout.columnOf[index]] {
      label = heading
    } else if beside != nil {
      label = beside
    } else if let place = column.firstIndex(of: index), place > 0, layout.content[column[place - 1]] == .words,
      layout.cells[column[place - 1]].rect.minY - rect.maxY < 4
    {
      let upper = layout.cells[column[place - 1]]
      label = name(upper, side: .above)
      // The name of an empty box fills its own. One with room to spare holds something of its own.
      if let named = label, upper.rect.height > named.rect.height * 2 { isLoose = true }
    }
    // Below `Received by`, the row says whether it is the date or the signature that is missing.
    if let heading = label, heading.side == .above, heard.purpose(of: heading.text) == nil,
      let start = layout.rows[layout.rowOf[index]].first, start != index,
      let own = name(layout.cells[start], side: .left), heard.purpose(of: own.text) != nil
    {
      label = own
    }
    // `Tax paid | 7 | ____`: the number of the line is not its name.
    if let left, let text = label?.text, label?.side == .left, text.count(where: \.isLetter) < 2 {
      label = neighbour(leftOf: left.rect, in: places).flatMap { name($0, side: .left) }
    }
    if let text = label?.text, text.count(where: \.isLetter) < 2 { label = nil }

    var sureness = Sureness("empty cell", -0.6)
    let (reason, weight) = gap(
      index, in: layout, label: label, beside: beside, isHeaded: !headings.isEmpty, isRecord: isRecord,
      isNextTo: left.map { rect.minX - $0.rect.maxX < 5 } ?? false)
    sureness.add(reason, weight)
    if isLoose { sureness.add("the words above have room of their own", -1.2) }
    if let label {
      if Self.isReserved(label.text) { sureness.add("someone else fills this in", -5) }
      sureness.add("what its words ask for", max(-1, min(1.5, judge(label.text).weight * 0.8)))
    }
    if layout.cells[index].rest != nil { sureness.add("a unit in it", 1) }
    var blank = candidate(in: layout.cells[index].rest ?? rect, label: label, .cell, sureness)
    blank.frame = rect
    blank.hasUnreadLabel = label == nil && layout.hasHeader
    blank.table = group
    return blank
  }

  private func phraseBeside(_ rect: CGRect) -> Phrase? {
    phraseBands.touching(CGRect(x: rect.minX - 60, y: rect.midY - 2, width: 59, height: 4))
      .filter { $0.rect.maxX <= rect.minX && abs($0.rect.midY - rect.midY) < rect.height * 0.4 }
      .max { $0.rect.maxX < $1.rect.maxX }
  }

  /// What the cells around an empty one say about it.
  private func gap(
    _ index: Int, in layout: Layout, label: Label?, beside: Label?, isHeaded: Bool, isRecord: Bool, isNextTo: Bool
  ) -> (StaticString, Double) {
    let row = layout.rows[layout.rowOf[index]]
    let column = layout.columnOf[index]
    if layout.isBodyFree {
      guard filledCount(layout) == 0, !isHeaded else { return ("nothing in the table is filled in", 1.2) }
      return layout.bodyCount >= 24 ? ("a bare grid", -1.6) : ("a bare table", -0.4)
    }
    let besides = beside.map { judge($0.text).weight } ?? 0
    var best: (StaticString, Double) = ("a gap among filled cells", -2.6)
    func offer(_ reason: StaticString, _ weight: Double) { if weight > best.1 { best = (reason, weight) } }

    // `Name | ____ | Date | ____`
    if isNextTo, besides >= 1.3 {
      // The words of one column of a form all ask. In a list of payments one of them may sound like it.
      let names = row.prefix { $0 != index }.last.map { layout.columns[layout.columnOf[$0]] } ?? []
      let filled = names.compactMap { name(layout.cells[$0], side: .left) }
      let asking = filled.count { judge($0.text).weight >= 1 }
      if asking * 2 >= filled.count, !layout.hasHeader || asking == filled.count {
        offer("next to words that ask", 0.6)
      }
    }
    if isNextTo, besides >= 0, row.count <= 2 {
      let alike = layout.columns[column].filter { !layout.isInHeader($0) }
      let empty = alike.count { layout.content[$0] == .empty || layout.content[$0] == .ticks }
      offer("behind the name of its row", empty * 2 >= alike.count ? 0.2 : -1)
    }
    if !layout.hasHeader, label?.side == .above, let label {
      let asking = judge(label.text)
      if asking.weight >= 0 { offer("below its name", asking.isClear ? 0.5 : 0) }
    }
    // Where others have signed, an empty place is still to be signed, and dated with it. A list of repairs has gaps in
    // other places too, because not everything in it has happened yet.
    if !isRecord, layout.rows.count <= 5 || asksToSign(around: layout) {
      switch label.flatMap({ heard.purpose(of: $0.text) }) {
      case .signature: offer("still to be signed", 0.9)
      case .date where isUnsigned(index, in: layout): offer("goes with a signature", 0.8)
      default: break
      }
    }
    // A column to fill in stands among columns that are full. In a planner all columns have gaps.
    if layout.columnIsFree[column],
      layout.columns.indices.allSatisfy({ layout.columnIsFree[$0] || layout.columnIsFull[$0] })
    {
      offer("a free column", 0.9)
    }
    if layout.hasHeader, let tail = layout.tail, layout.rowOf[index] >= tail {
      // Room for more entries below those that are there, but only if the headings ask for something personal.
      // Bills are printed with empty rows too.
      let isPersonal = layout.rows[0].contains { index in
        name(layout.cells[index], side: .above).flatMap { heard.purpose(of: $0.text) }
          .map { [.date, .signature, .name].contains($0) } ?? false
      }
      let free = layout.rows.count - tail
      offer("free rows at the end", isPersonal && !isRecord ? (free * 2 > layout.rows.count - 1 ? 1 : 0.6) : -0.8)
    }
    return best
  }

  /// Whether words outside a table say that its empty places are there to be signed: `Everybody signs here.`
  private func asksToSign(around layout: Layout) -> Bool {
    let table = layout.cells.reduce(CGRect.null) { $0.union($1.rect) }
    return phrases.contains { !table.contains($0.rect.middle) && Signatory.mentionsSigning($0.text) }
  }

  /// Whether a table has gaps in places that aren't for a signature or its date.
  private func hasOtherGaps(_ layout: Layout) -> Bool {
    func isForSigning(_ label: Label?) -> Bool {
      label.flatMap { heard.purpose(of: $0.text) }.map { [.signature, .date].contains($0) } ?? false
    }
    let last = layout.rows.lastIndex { row in
      row.contains { layout.content[$0] == .words && !layout.isName($0) }
    }
    return layout.cells.indices.contains { index in
      guard layout.content[index] == .empty, !layout.isInHeader(index), !layout.isName(index),
        layout.rowOf[index] < last ?? 0
      else { return false }
      let (row, column) = (layout.rows[layout.rowOf[index]], layout.columns[layout.columnOf[index]])
      return ![row.first, column.first].contains { isForSigning($0.flatMap { name(layout.cells[$0], side: .above) }) }
    }
  }

  /// Whether the cell right above or below one, or beside it, is empty and there for a signature.
  private func isUnsigned(_ index: Int, in layout: Layout) -> Bool {
    let (column, row) = (layout.columns[layout.columnOf[index]], layout.rows[layout.rowOf[index]])
    func isForSigning(_ cell: Int?) -> Bool {
      cell.flatMap { name(layout.cells[$0], side: .above) }.flatMap { heard.purpose(of: $0.text) } == .signature
    }
    func near(_ line: [Int]) -> [Int] {
      guard let place = line.firstIndex(of: index) else { return [] }
      return line[max(0, place - 1)...min(line.count - 1, place + 1)].filter {
        $0 != index && layout.content[$0] == .empty
      }
    }
    return near(column).contains { isForSigning(layout.rows[layout.rowOf[$0]].first) }
      || near(row).contains { isForSigning(layout.columns[layout.columnOf[$0]].first) }
  }

  private func filledCount(_ layout: Layout) -> Int { layout.content.count { $0 == .words || $0 == .marked } }

  static func isTotal(_ cell: Box) -> Bool {
    cell.words.count <= 3
      && cell.words.contains { word in
        ["total", "totals", "subtotal", "sum", "summe", "gesamt", "somme", "totale", "suma", "razem", "totaal"]
          .contains(word.text.lowercased().trimmingCharacters(in: .punctuationCharacters))
      }
  }

  private func isLevel(_ a: CGRect, with b: CGRect) -> Bool {
    overlap(a.minY...a.maxY, b.minY...b.maxY) > b.height * 0.6
  }

  private func hasEmptyNeighbour(rightOf rect: CGRect, in cells: Bands<Box>) -> Bool {
    cells.touching(CGRect(x: rect.maxX, y: rect.midY - 1, width: 5, height: 2)).contains {
      $0.words.isEmpty && $0.isClear && abs($0.rect.minX - rect.maxX) < 5 && isLevel($0.rect, with: rect)
    }
  }

  /// The words a row starts with, past any other empty cells.
  private func neighbour(leftOf rect: CGRect, in cells: Bands<Box>) -> Box? {
    var edge = rect.minX
    for _ in 0..<60 {
      let beside = cells.touching(CGRect(x: edge - 5, y: rect.midY - 1, width: 5, height: 2))
      guard let left = beside.first(where: { abs(edge - $0.rect.maxX) < 5 && isLevel($0.rect, with: rect) }) else {
        return nil
      }
      if !left.words.isEmpty { return left }
      guard left.rect.minX < edge - 3 else { return nil }
      edge = left.rect.minX
    }
    return nil
  }

  private func name(_ cell: Box, side: Blank.Side) -> Label? {
    guard !cell.words.isEmpty, cell.words.count <= 24 else { return nil }
    let lines = PageText.lines(cell.words)
    let text = lines.map(\.text).joined(separator: " ")
    guard text.count <= Limits.labelLength, let first = lines.first else { return nil }
    return Label(text: text, side: side, rect: lines.reduce(CGRect.null) { $0.union($1.rect) }, size: first.size)
  }
}
