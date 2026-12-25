import CoreGraphics

// Rows of small squares for one letter each.
extension BlankFinder {
  /// Letters printed faintly in or near the squares of a date.
  static func isDateGuide(_ text: String) -> Bool {
    let letters = text.uppercased().filter(\.isLetter)
    guard (2...8).contains(letters.count), text.count <= 18 else { return false }
    let guides = [
      "DDMMYYYY", "MMDDYYYY", "YYYYMMDD", "DDMMYY", "MMDDYY", "TTMMJJJJ", "TTMMJJ", "JJMMAAAA", "JJMMAA", "DDMMAAAA",
      "GGMMAAAA", "DDMMJJJJ", "DMY", "MDY", "DDMMRRRR", "MMYYYY", "MMYY", "DD", "MM", "YYYY", "TT", "JJ", "JJJJ",
      "AAAA", "YY",
      "DAYMONTHYEAR",
    ]
    return guides.contains(letters)
  }

  /// On a scan, the thin gaps between squares can close up, so that several look like one long box.
  private func partRuns(_ boxes: inout [Box]) {
    let small = boxes.filter {
      !$0.isUsed && $0.words.isEmpty && $0.isClear && (8...30).contains($0.rect.width)
        && (10...36).contains($0.rect.height)
    }
    let bands = Bands(small) { $0.rect }
    var added: [Box] = []
    for index in boxes.indices where boxes[index].words.isEmpty && boxes[index].isClear && !boxes[index].isUsed {
      let rect = boxes[index].rect
      guard (10...36).contains(rect.height), rect.width > rect.height * 1.2 else { continue }
      let row = bands.touching(CGRect(x: rect.minX - 400, y: rect.midY - 1, width: rect.width + 800, height: 2)).map(
        \.rect
      )
      .filter { abs($0.height - rect.height) < 1.6 && abs($0.midY - rect.midY) < 1.2 && $0.width < rect.height * 1.4 }
      .sorted { $0.minX < $1.minX }
      let width = row.map(\.width).median
      let steps = zip(row, row.dropFirst()).map { $1.minX - $0.minX }.filter { $0 < width * 1.5 }
      guard row.count >= 3, steps.count >= 2, let pitch = steps.min(), pitch >= width else { continue }
      let count = Int(((rect.width + pitch - width) / pitch).rounded())
      guard count >= 2, count <= 60, abs(CGFloat(count) * pitch - (pitch - width) - rect.width) < 2.5 else { continue }
      boxes[index].isUsed = true
      let step = (rect.width - width) / CGFloat(count - 1)
      added += (0..<count).map {
        Box(rect: CGRect(x: rect.minX + CGFloat($0) * step, y: rect.minY, width: width, height: rect.height))
      }
    }
    boxes += added + missingSquares(between: small.map(\.rect) + added.map(\.rect))
  }

  /// `___-__-____` on a scan: what is printed in some squares between the parts of a number was seen, though not read.
  /// Nobody writes there.
  private func partedAtDashes(_ groups: [[CGRect]]) -> [[CGRect]] {
    let parts = groups.flatMap { group in
      group.split(omittingEmptySubsequences: false, whereSeparator: holdsDash).map(Array.init)
    }
    return parts.count > groups.count && parts.allSatisfy { $0.count >= 2 } ? parts : groups
  }

  /// Whether there is a short stroke in the middle of a square, and nothing else in it.
  private func holdsDash(_ rect: CGRect) -> Bool {
    let middle = CGRect(x: rect.midX - 1.2, y: rect.midY - 2, width: 2.4, height: 4)
    guard rect.width >= 8, rect.height >= 12, let ink = picture.look(at: middle)?.ink, ink > 0.12 else { return false }
    let (upper, lower) = (rect.midY + 3, rect.midY - 3)
    let around = [
      CGRect(x: rect.minX + 2, y: upper, width: rect.width - 4, height: rect.maxY - 2 - upper),
      CGRect(x: rect.minX + 2, y: rect.minY + 2, width: rect.width - 4, height: lower - rect.minY - 2),
      CGRect(x: rect.minX + 1.6, y: lower, width: 1.6, height: 6),
      CGRect(x: rect.maxX - 3.2, y: lower, width: 1.6, height: 6),
    ]
    return around.allSatisfy(hasNoInk)
  }

  /// White squares on tinted paper that grain hid, where there is one on either side.
  private func missingSquares(between squares: [CGRect]) -> [Box] {
    let bands = Bands(squares) { $0 }
    var found: [Box] = []
    for left in squares {
      let alike = bands.touching(CGRect(x: left.maxX + 1, y: left.midY - 1, width: left.width * 4, height: 2)).filter {
        $0.minX > left.maxX && abs($0.midY - left.midY) < 1.2 && abs($0.width - left.width) < 1.6
      }
      guard let right = alike.min(by: { $0.minX < $1.minX }) else { continue }
      let count = ((right.minX - left.minX) / (left.width + 1.4)).rounded()
      guard count >= 2, count <= 4 else { continue }
      let step = (right.minX - left.minX) / count
      let above = CGRect(x: left.minX, y: left.maxY + 1.2, width: right.maxX - left.minX, height: 1.6)
      guard step - left.width > 0.3, step - left.width < 3.4,
        let white = picture.mean(left.insetBy(dx: 2, dy: 2)), let tint = picture.mean(above), white - tint >= 5
      else { continue }
      for place in 1..<Int(count) {
        let rect = left.offsetBy(dx: CGFloat(place) * step, dy: 0)
        // Both the square and the gap in front of it have to be there.
        let gap = CGRect(
          x: rect.minX - (step - left.width) / 2 - 0.4, y: rect.minY + 2, width: 0.8, height: rect.height - 4)
        guard let level = picture.mean(rect.insetBy(dx: 2, dy: 2)), abs(level - white) < (white - tint) * 0.4,
          let between = picture.mean(gap), white - between > (white - tint) * 0.2
        else { break }
        found.append(Box(rect: rect))
      }
    }
    return found
  }

  /// One box for a whole number, parted into squares by short strokes: the usual place for an account number.
  func dividedBoxes(_ boxes: inout [Box]) throws -> [Candidate] {
    var found: [Candidate] = []
    for index in boxes.indices where !boxes[index].isUsed && boxes[index].words.isEmpty && boxes[index].shape != .circle
    {
      let rect = boxes[index].rect
      guard (9...40).contains(rect.height), rect.width >= rect.height * 1.5, rect.width >= 24 else { continue }
      try watch.check()
      let strokes = uprightBands.touching(rect).filter { stroke in
        stroke.across > rect.minX + 4 && stroke.across < rect.maxX - 4 && stroke.length >= 2
          && stroke.length < rect.height + 3 && stroke.thickness < 2.4
          && (stroke.lo < rect.minY + 1.6 || stroke.hi > rect.maxY - 1.6)
          && stroke.lo > rect.minY - 3 && stroke.hi < rect.maxY + 3
      }
      var posts = [rect.minX]
      for stroke in strokes.sorted(by: { $0.across < $1.across }) where stroke.across - (posts.last ?? 0) > 2 {
        posts.append(stroke.across)
      }
      posts.append(rect.maxX)
      let widths = zip(posts, posts.dropFirst()).map { $1 - $0 }
      let width = widths.median
      guard posts.count >= 4, (7...36).contains(width), width < rect.height * 2,
        widths.allSatisfy({ abs($0 - width) < max(1.4, width * 0.14) })
      else { continue }
      let cells = zip(posts, posts.dropFirst()).map {
        CGRect(x: $0, y: rect.minY, width: $1 - $0, height: rect.height).insetBy(dx: 0.3, dy: 0)
      }
      let isFree = cells.allSatisfy { picture.isEmpty($0.insetBy(dx: 1.6, dy: 1.6), allowing: isScan ? 0.06 : 0.02) }
      guard isFree, !isCovered(rect) else { continue }
      boxes[index].isUsed = true
      found.append(comb([cells], Sureness("box parted into squares", 2)))
    }
    return found
  }

  func combs(from boxes: inout [Box]) -> [Candidate] {
    if isScan { partRuns(&boxes) }
    func isCell(_ box: Box) -> Bool {
      let rect = box.rect
      return !box.isUsed && box.shape != .circle && (6...36).contains(rect.width) && (7...44).contains(rect.height)
        && (0.35...1.8).contains(rect.width / rect.height)
        && (box.words.isEmpty ? box.isClear : box.words.count == 1 && box.words[0].text.count == 1)
    }
    let cells = boxes.indices.filter { isCell(boxes[$0]) }

    let sizes = Dictionary(grouping: boxes.compactMap(\.group)) { $0 }.mapValues(\.count)

    // Cells of one size side by side.
    var rows: [[Int]] = []
    var open: [Int: [Int]] = [:]
    for index in cells.sorted(by: { boxes[$0].rect.minX < boxes[$1].rect.minX }) {
      let rect = boxes[index].rect
      let key = Int((rect.midY / 6).rounded(.down))
      var match: Int?
      for near in [key, key - 1, key + 1] where match == nil {
        match = (open[near] ?? []).suffix(32).last { row in
          guard let last = rows[row].last.map({ boxes[$0].rect }) else { return false }
          return abs(last.midY - rect.midY) < 1.6 && abs(last.height - rect.height) < max(1.5, rect.height * 0.12)
            && abs(last.width - rect.width) < max(1.5, rect.width * 0.2) && rect.minX - last.maxX > -1
            && rect.minX - last.maxX < rect.width * 3 && separates(last, rect)
        }
      }
      if let match {
        rows[match].append(index)
      } else {
        rows.append([index])
        open[key, default: []].append(rows.count - 1)
      }
    }

    var found: [Candidate] = []
    let grids = stackedRows(rows.map { $0.map { boxes[$0].rect } })
    let squares = Bands(boxes.map(\.rect).filter { $0.width <= 44 && $0.height <= 44 }) { $0 }
    for (place, row) in rows.enumerated() where row.count >= 2 {
      // Graph paper, puzzles and timetables are made of squares too, but not one letter goes in each. Several rows
      // for one name or address are much wider than they are high.
      let stack = grids[place]
      if stack >= 8 || stack >= 5 && row.count * 2 < stack * 5 {
        if row.count >= 6 { for index in row { boxes[index].isUsed = true } }
        if row.count >= 6 || stack >= 8 { continue }
      }
      let rects = row.map { boxes[$0].rect }
      // Where words or dots fill some squares of a grid, what is left over looks like short rows.
      let reach = rects[0].height * 9
      let around = rects.reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -2, dy: -reach)
      let near = squares.touching(around).filter { other in
        abs(other.width - rects[0].width) < 1.6 && abs(other.height - rects[0].height) < 1.6
          && other.minX > around.minX && other.maxX < around.maxX && abs(other.midY - rects[0].midY) > 4
      }
      // Rows of a grid stand wall to wall. Those of a form have room between them.
      let isInGrid = near.contains { abs(abs($0.midY - rects[0].midY) - rects[0].height) < 2.5 }
      if isInGrid, near.count > (stack - 1) * row.count + max(4, row.count) { continue }
      if stack >= 2 && (row.count < 8 || rects[0].width > 26) { continue }
      var groups: [[CGRect]] = []
      // Squares of one group may share a wall or stand a little apart. The gaps between groups are wider.
      let narrowest = zip(rects, rects.dropFirst()).map { $1.minX - $0.maxX }.min() ?? 0
      let within = narrowest < rects[0].width * 0.5 ? max(2.4, narrowest * 1.5 + 0.8) : 0
      for rect in rects {
        if let last = groups.last?.last, rect.minX - last.maxX <= within {
          groups[groups.count - 1].append(rect)
        } else {
          groups.append([rect])
        }
      }
      let singles = groups.filter { $0.count == 1 }.count
      if singles == groups.count {
        // Squares that stand apart are one answer only when nothing names each of them.
        let gaps = zip(rects, rects.dropFirst()).map { $1.minX - $0.maxX }
        guard rects.count >= 4, let widest = gaps.max(), let narrowest = gaps.min(), widest < rects[0].width * 0.75,
          widest - narrowest < 2, !areNamedOneByOne(rects)
        else { continue }
        groups = [rects]
      } else if singles > 0, groups.count > 1 {
        continue
      }
      guard rects.count >= 3 || (rects.count == 2 && rects[0].width < 24), !areNamedOneByOne(rects) else { continue }
      let letters = row.flatMap { boxes[$0].words.map(\.text) }
      let isGuided = Self.isDateGuide(letters.joined())
      guard letters.isEmpty || isGuided else { continue }
      for index in row { boxes[index].isUsed = true }
      var sureness = Sureness("row of squares", rects.count >= 4 ? 1.8 : rects.count == 3 ? 1 : 0.2)
      // Squares that hang together with other shapes are as likely to be stairs on a plan.
      if stack == 1, boxes[row[0]].group.map({ (sizes[$0] ?? 0) > row.count + 1 }) == true {
        sureness.add("part of a larger drawing", -0.6)
      }
      if stack > 1 { sureness.add("several rows of squares", -0.3 * Double(stack - 1)) }
      if isGuided { sureness.add("letters that show how to write a date", 1) }
      found.append(comb(isScan ? partedAtDashes(groups) : groups, sureness, purpose: isGuided ? .date : nil))
    }
    return found
  }

  func comb(_ groups: [[CGRect]], _ sureness: Sureness, purpose: Blank.Purpose? = nil) -> Candidate {
    let rects = groups.flatMap { $0 }
    let area = rects.reduce(CGRect.null) { $0.union($1) }
    let height = rects.map(\.height).median
    let width = rects.map(\.width).median
    let size = min(16, height * 0.72, width * 1.05)
    // Capitals are about 0.72 of their size high, and these sit in the middle of the squares.
    let y = area.midY - size * 0.36
    return Candidate(
      kind: .comb, rect: area, lines: [.init(lo: area.minX, hi: area.maxX, y: y)], groups: groups, size: size,
      purpose: purpose, origin: .squares, sureness: sureness)
  }

  /// Nothing but a slash, dot or dash stands between two squares.
  func separates(_ left: CGRect, _ right: CGRect) -> Bool {
    let gap = CGRect(x: left.maxX, y: left.minY, width: max(0, right.minX - left.maxX), height: left.height)
    guard gap.width > 1 else { return true }
    // A name right above the squares can reach down to them a little.
    return wordBands.touching(gap.insetBy(dx: 0.5, dy: 1)).allSatisfy { word in
      word.rect.midY > gap.maxY || word.rect.midY < gap.minY || !word.text.contains { $0.isLetter || $0.isNumber }
    }
  }

  /// For each row of cells, how many rows of cells lie wall to wall with it, itself included.
  func stackedRows(_ rows: [[CGRect]]) -> [Int] {
    let spans = rows.map { $0.reduce(CGRect.null) { $0.union($1) } }
    var heights = [Int](repeating: 1, count: rows.count)
    let order = rows.indices.sorted { spans[$0].minY < spans[$1].minY }
    var run: [Int] = []
    var runs: [[Int]] = []
    for index in order where rows[index].count >= 2 {
      if let last = run.last, spans[index].minY - spans[last].maxY < 3, spans[index].minY - spans[last].maxY > -1,
        abs(spans[index].minX - spans[last].minX) < 3, rows[index].count == rows[last].count
      {
        run.append(index)
      } else {
        runs.append(run)
        run = [index]
      }
    }
    runs.append(run)
    for run in runs { for index in run { heights[index] = run.count } }
    return heights
  }

  /// Whether most squares have words of their own above or below them, as on a scale from 1 to 5.
  func areNamedOneByOne(_ rects: [CGRect]) -> Bool {
    func count(_ area: (CGRect) -> CGRect) -> Int {
      rects.filter { rect in
        phraseBands.touching(area(rect)).contains {
          abs($0.rect.midX - rect.midX) < rect.width * 0.4 && $0.rect.width < rect.width * 2.2
            && !Self.isDateGuide($0.text) && !($0.text.count == 1 && "DMYJTAG".contains($0.text))
        }
      }.count
    }
    let above = count { CGRect(x: $0.minX, y: $0.maxY, width: $0.width, height: 10) }
    let below = count { CGRect(x: $0.minX, y: $0.minY - 10, width: $0.width, height: 10) }
    return max(above, below) * 10 >= rects.count * 6
  }

  /// Combs without a top: a line with short walls standing on it, or a row of short lines.
  func openCombs() throws -> [Candidate] {
    var found: [Candidate] = []
    var pieces: [(rule: Rule, cells: [CGRect])] = []
    for (index, rule) in level.enumerated() where rule.length >= 24 && rule.source != .dots && !edges.contains(index) {
      try watch.check()
      let above = uprightBands.touching(
        CGRect(x: rule.lo - 2, y: rule.far - 1, width: rule.length + 4, height: 3))
      let walls = above.filter { wall in
        wall.lo > rule.near - 2 && wall.lo < rule.far + 2 && (2...26).contains(wall.length)
      }.sorted { $0.across < $1.across }
      guard walls.count >= 2 else { continue }
      var posts = walls.map(\.across)
      if let first = posts.first, first - rule.lo > 5 { posts.insert(rule.lo, at: 0) }
      if let last = posts.last, rule.hi - last > 5 { posts.append(rule.hi) }
      let widths = zip(posts, posts.dropFirst()).map { $1 - $0 }
      let width = widths.median
      guard widths.count >= 2, (7...36).contains(width), widths.allSatisfy({ abs($0 - width) < max(1.2, width * 0.12) })
      else { continue }
      let height = min(
        max(walls.map(\.length).median, width * 1.15), clearance(above: rule, from: rule.lo, to: rule.hi))
      guard height >= 7 else { continue }
      let cells = zip(posts, posts.dropFirst()).map {
        CGRect(x: $0, y: rule.far, width: $1 - $0, height: height).insetBy(dx: 0.3, dy: 0)
      }
      // Along the axis of a graph there are numbers below the marks.
      guard wordBands.touching(CGRect(x: rule.lo, y: rule.far + 2, width: rule.length, height: height * 0.6)).isEmpty,
        !areNamedOneByOne(cells)
      else { continue }
      pieces.append((rule, cells))
    }
    pieces.sort { ($0.rule.far.rounded(), $0.rule.lo) < ($1.rule.far.rounded(), $1.rule.lo) }
    var index = 0
    while index < pieces.count {
      var whole = pieces[index].rule
      var groups = [pieces[index].cells]
      let width = groups[0][0].width
      index += 1
      while index < pieces.count, abs(pieces[index].rule.far - whole.far) < 1,
        abs(pieces[index].cells[0].width - width) < 2,
        pieces[index].rule.lo > whole.hi, pieces[index].rule.lo - whole.hi < width * 2.6
      {
        whole.hi = pieces[index].rule.hi
        groups.append(pieces[index].cells)
        index += 1
      }
      if groups.joined().count >= 3 {
        found.append(resting(comb(groups, Sureness("line with short walls", 1.4)), on: whole))
      }
    }
    found += dashCombs()
    return found
  }

  /// A row of equal short lines, one for each letter.
  func dashCombs() -> [Candidate] {
    let short = level.indices.filter {
      // Shorter ones are the dashes of a line, such as one to cut along.
      (7.5...26).contains(level[$0].length) && !level[$0].isBroken && !edges.contains($0)
    }
    .map { level[$0] }
    .sorted { ($0.far.rounded(), $0.lo) < ($1.far.rounded(), $1.lo) }
    var found: [Candidate] = []
    var index = 0
    while index < short.count {
      var groups = [[short[index]]]
      index += 1
      while index < short.count, let last = groups.last?.last, abs(short[index].far - last.far) < 0.8,
        abs(short[index].length - last.length) < 1.2
      {
        let gap = short[index].lo - last.hi
        if gap > 0.8, gap < max(5, last.length * 0.7) {
          groups[groups.count - 1].append(short[index])
        } else if gap > 0.8, gap < last.length * 2.2, groups[groups.count - 1].count >= 2 {
          groups.append([short[index]])
        } else {
          break
        }
        index += 1
      }
      if groups.count > 1, groups[groups.count - 1].count < 2 { groups.removeLast() }
      let row = groups.flatMap { $0 }
      let gaps = groups.flatMap { group in zip(group, group.dropFirst()).map { $1.lo - $0.hi } }
      guard row.count >= 4, gaps.allSatisfy({ abs($0 - gaps.median) < 1.2 }), let first = row.first, let last = row.last
      else {
        continue
      }
      var whole = first
      whole.hi = last.hi
      let height = min(first.length * 1.3 + 4, clearance(above: whole, from: whole.lo, to: whole.hi))
      guard height >= 7, textOn(whole).isEmpty else { continue }
      let cells = groups.map { $0.map { CGRect(x: $0.lo, y: $0.far, width: $0.length, height: height) } }
      found.append(resting(comb(cells, Sureness("row of short lines", 1)), on: whole))
    }
    return found
  }

  /// Puts letters on the printed line instead of in the middle of the space above it.
  func resting(_ comb: Candidate, on rule: Rule) -> Candidate {
    var comb = comb
    comb.lines = [.init(lo: rule.lo, hi: rule.hi, y: rule.far, slope: rule.slope)]
    comb.isRuled = true
    return comb
  }
}
