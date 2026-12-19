import CoreGraphics

/// How exactly two edges have to meet. Scans need more room than drawings.
struct Fit {
  var across: CGFloat
  var join: CGFloat
  var corner: CGFloat

  static let drawn = Fit(across: 0.7, join: 1.2, corner: 1.6)
  static let scanned = Fit(across: 1.1, join: 2, corner: 2.8)
}

/// A closed space between two level and two upright lines.
struct Face {
  var rect: CGRect
  var bottom: Int
  var top: Int
  var left: Int
  var right: Int
}

enum Lattice {
  // MARK: - Joining pieces

  /// Puts together lines that were drawn in pieces, such as one for every table cell.
  static func joined(_ rules: [Rule], fit: Fit) -> [Rule] {
    // The dashes of two cells touch where the cells do, so they are put together before anything else is.
    joinDashes(join(joinDashes(rules), fit: fit))
  }

  private static func join(_ rules: [Rule], fit: Fit) -> [Rule] {
    var joined: [Rule] = []
    var rows: [Int: [Int]] = [:]
    for rule in rules.sorted(by: { ($0.lo, $0.across) < ($1.lo, $1.across) }) {
      let row = Int(rule.across.rounded(.down))
      var match: Int?
      for key in row - 2...row + 2 where match == nil {
        match = (rows[key] ?? []).suffix(48).last { index in
          let other = joined[index]
          // A scan loses some dots, so pieces of a dotted line may be further apart.
          let gap = other.isBroken && rule.isBroken && rule.source == .scanned ? 12 : fit.join
          if other.isSeparate && rule.isSeparate && rule.lo > other.hi { return false }
          return abs(other.across - rule.across) <= fit.across && rule.lo <= other.hi + gap
            && (other.thickness < 1.5 && rule.thickness < 1.5 || abs(other.thickness - rule.thickness) < 1)
        }
      }
      guard let match else {
        joined.append(rule)
        rows[row, default: []].append(joined.count - 1)
        continue
      }
      let before = joined[match]
      // The longer piece says where the line is, so a stray end can't move it. A line the page draws
      // itself is exact, so the picture of it never replaces it.
      if before.source == rule.source ? rule.length > before.length : rule.source == .drawn {
        joined[match].source = rule.source
        joined[match].near = rule.near
        joined[match].far = rule.far
        joined[match].slope = rule.slope
      }
      joined[match].hi = max(before.hi, rule.hi)
      joined[match].isBroken = before.isBroken || rule.isBroken
    }
    return joined
  }

  /// The lines that single dots make, without the dots that stand alone.
  static func dotted(_ dots: [Rule]) -> [Rule] { joinDashes(dots).filter(\.isBroken) }

  /// Dots and dashes that were each drawn on their own become one broken line.
  private static func joinDashes(_ rules: [Rule]) -> [Rule] {
    let isShort: (Rule) -> Bool = { $0.length <= 7 && $0.source == .drawn }
    let short = rules.filter(isShort).sorted { ($0.across.rounded(), $0.lo) < ($1.across.rounded(), $1.lo) }
    guard short.count >= 4 else { return rules }
    var kept = rules.filter { !isShort($0) }
    var index = 0
    while index < short.count {
      var end = index + 1
      while end < short.count, abs(short[end].across - short[index].across) < 0.4,
        short[end].lo - short[end - 1].hi < 6, abs(short[end].length - short[index].length) < 1.5
      { end += 1 }
      if end - index >= 4 {
        var whole = short[index]
        whole.hi = short[index..<end].map(\.hi).max() ?? whole.hi
        whole.isBroken = true
        kept.append(whole)
      } else {
        kept.append(contentsOf: short[index..<end])
      }
      index = end
    }
    return kept
  }

  /// Tables are often printed without their outer sides. The lines still say where those would be.
  /// `hasWords` says whether there are any in a row.
  static func sides(for level: [Rule], upright: [Rule], fit: Fit, hasWords: (CGRect) -> Bool) -> [Rule] {
    let sorted = level.filter { $0.length > 60 }.sorted { $0.across > $1.across }
    let bands = Bands(upright) { CGRect(x: $0.near, y: $0.lo, width: $0.thickness, height: $0.length) }
    var added: [Rule] = []
    var seen = Set<Int>()
    for start in sorted.indices where !seen.contains(start) {
      // All lines of one table share both ends.
      var stack = [start]
      for next in sorted.indices[(start + 1)...].prefix(400) where !seen.contains(next) {
        let last = sorted[stack[stack.count - 1]]
        if last.near - sorted[next].far > 90 { break }
        let isAlike = abs(sorted[next].lo - last.lo) < 2.5 && abs(sorted[next].hi - last.hi) < 2.5
        if isAlike, last.near - sorted[next].far > 8 { stack.append(next) }
      }
      seen.formUnion(stack)
      var rows: [(hasInnerWall: Bool, isTable: Bool, hasWords: Bool, height: CGFloat, missing: [Rule])] = []
      for (above, below) in zip(stack, stack.dropFirst()) {
        let upper = sorted[above]
        let lower = sorted[below]
        let walls = bands.touching(
          CGRect(x: upper.lo - 2, y: lower.far + 1, width: upper.length + 4, height: max(1, upper.near - lower.far - 2))
        ).filter { $0.lo <= lower.far + fit.corner && $0.hi >= upper.near - fit.corner }
        let missing = [upper.lo, upper.hi].filter { x in !walls.contains { abs($0.across - x) < 3 } }
        let inner = walls.count { $0.across > upper.lo + 4 && $0.across < upper.hi - 4 }
        rows.append(
          (
            // More than that are the squares for single letters.
            inner > 0, (1...8).contains(inner),
            hasWords(CGRect(x: upper.lo, y: lower.far, width: upper.length, height: upper.near - lower.far)),
            upper.near - lower.far,
            missing.map { Rule(lo: lower.across, hi: upper.across, near: $0, far: $0) }
          ))
      }
      // Rows between two others that have cells belong to the same table, as long as each has words of its own. Without
      // any they are lines to write on.
      var inTable = Set<Int>()
      let walled = rows.indices.filter { rows[$0].isTable }
      for (upper, lower) in zip(walled, walled.dropFirst()) where lower - upper <= 5 {
        let between = upper...lower
        let highest = max(rows[upper].height, rows[lower].height)
        if between.allSatisfy({ rows[$0].hasWords && rows[$0].height < highest * 1.5 }) { inTable.formUnion(between) }
      }
      for (place, row) in rows.enumerated() {
        if inTable.contains(place) {
          added += row.missing
          continue
        }
        // A row with a single cell has no wall of its own, but the rows next to it do.
        let beside = [place - 1, place + 1].filter(rows.indices.contains).map { rows[$0] }
        if row.hasInnerWall
          || beside.contains(where: {
            $0.hasInnerWall && row.height < $0.height * 1.5 && row.missing.count == $0.missing.count
          })
        {
          added += row.missing
        }
      }
    }
    return added
  }

  /// The sides of round frames that have lines inside them reaching to their edge: a table with round corners. Its outer
  /// cells are closed by the frame and by nothing else.
  static func sides(of frames: [Frame], around level: [Rule], and upright: [Rule]) -> (level: [Rule], upright: [Rule]) {
    var found: (level: [Rule], upright: [Rule]) = ([], [])
    let large = frames.filter { $0.rect.width >= 60 && $0.rect.height >= 24 }
    guard !large.isEmpty else { return found }
    let rows = Bands(level) { $0.levelRect() }
    let walls = Bands(upright) { CGRect(x: $0.near, y: $0.lo, width: $0.thickness, height: $0.length) }
    for rect in large.map(\.rect) {
      let reachesSide = rows.touching(rect.insetBy(dx: 0, dy: 6)).contains {
        min(abs($0.lo - rect.minX), abs($0.hi - rect.maxX)) < 3 && $0.length > 12 && $0.lo > rect.minX - 3
          && $0.hi < rect.maxX + 3
      }
      let reachesTop = walls.touching(rect.insetBy(dx: 6, dy: 0)).contains {
        min(abs($0.lo - rect.minY), abs($0.hi - rect.maxY)) < 3 && $0.length > 12 && $0.lo > rect.minY - 3
          && $0.hi < rect.maxY + 3
      }
      guard reachesSide || reachesTop else { continue }
      for y in [rect.minY - 0.5, rect.maxY + 0.5] {
        found.level.append(Rule(lo: rect.minX, hi: rect.maxX, near: y - 0.5, far: y + 0.5, source: .edge))
      }
      for x in [rect.minX - 0.5, rect.maxX + 0.5] {
        found.upright.append(Rule(lo: rect.minY, hi: rect.maxY, near: x - 0.5, far: x + 0.5, source: .edge))
      }
    }
    return found
  }

  // MARK: - Closed spaces

  /// Every smallest space with a printed line on all four sides.
  static func faces(level: [Rule], upright: [Rule], fit: Fit, watch: Watch) throws -> [Face] {
    // For each level line, the upright lines it meets from left to right, and the other way round.
    let order = upright.indices.sorted { upright[$0].across < upright[$1].across }
    var crossings = [[Int]](repeating: [], count: level.count)
    var meets = [[Int]](repeating: [], count: upright.count)
    let bands = Bands(Array(level.indices)) { level[$0].levelRect() }
    var total = 0
    for index in order {
      try watch.check()
      let wall = upright[index]
      let reach = CGRect(
        x: wall.near - fit.corner, y: wall.lo - fit.corner, width: wall.thickness + fit.corner * 2,
        height: wall.length + fit.corner * 2)
      for line in bands.touching(reach) {
        crossings[line].append(index)
        meets[index].append(line)
        total += 1
      }
      guard total <= Limits.shapes * 8 else { throw FormReadingError.tooComplex }
      meets[index].sort { level[$0].across < level[$1].across }
    }

    var faces: [Face] = []
    for bottom in level.indices where crossings[bottom].count >= 2 {
      try watch.check()
      let walls = crossings[bottom]
      let floor = level[bottom].across
      for (place, left) in walls.enumerated() {
        if place.isMultiple(of: 64) { try watch.check() }
        guard upright[left].hi > floor + fit.corner + 1, faces.count < Limits.cells else { continue }
        let ceilings = meets[left].filter { level[$0].across > floor + 3 }.prefix(24)
        guard !ceilings.isEmpty else { continue }
        search: for right in walls[(place + 1)...].prefix(48) {
          guard upright[right].across - upright[left].across > 3, upright[right].hi > floor + fit.corner + 1 else {
            continue
          }
          for top in ceilings where level[top].hi >= upright[right].across - fit.corner && meets[right].contains(top) {
            let rect = CGRect(
              x: upright[left].far, y: level[bottom].far, width: upright[right].near - upright[left].far,
              height: level[top].near - level[bottom].far)
            if rect.width > 3, rect.height > 3 {
              faces.append(Face(rect: rect, bottom: bottom, top: top, left: left, right: right))
            }
            break search
          }
        }
      }
    }
    return withoutRepeats(faces)
  }

  /// Where a thick wall runs along a thin one, the same space is found twice.
  private static func withoutRepeats(_ faces: [Face]) -> [Face] {
    var kept: [Face] = []
    var places: [Int: [Int]] = [:]
    func key(_ face: Face, _ x: Int, _ y: Int) -> Int {
      (Int((face.rect.midX / 4).rounded(.down)) + x) * 100_000 + Int((face.rect.midY / 4).rounded(.down)) + y
    }
    for face in faces {
      let near = (-1...1).flatMap { x in (-1...1).flatMap { y in places[key(face, x, y)] ?? [] } }
      let same = near.first { index in
        let common = kept[index].rect.overlap(with: face.rect)
        return common > 0.85 * max(kept[index].rect.area, face.rect.area)
      }
      if let same {
        if face.rect.area < kept[same].rect.area { kept[same] = face }
      } else {
        places[key(face, 0, 0), default: []].append(kept.count)
        kept.append(face)
      }
    }
    return kept
  }

  /// Numbers the groups of faces that share printed lines, so a table can be judged as a whole.
  static func groups(of faces: [Face], levelCount: Int) -> [Int] {
    var parent = Array(faces.indices)
    func root(_ index: Int) -> Int {
      var index = index
      while parent[index] != index {
        parent[index] = parent[parent[index]]
        index = parent[index]
      }
      return index
    }
    var firstWith: [Int: Int] = [:]
    for (index, face) in faces.enumerated() {
      for line in [face.bottom, face.top, levelCount + face.left, levelCount + face.right] {
        if let first = firstWith[line] { parent[root(index)] = root(first) } else { firstWith[line] = index }
      }
    }
    return faces.indices.map(root)
  }
}
