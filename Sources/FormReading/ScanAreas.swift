import CoreGraphics

// Even patches of paper: the insides of boxes, shaded panels and white boxes on tinted paper.
extension ScanReader {
  /// The grey that paper has once a scan has been evened. Not white, so that there is room for squares that
  /// are lighter than the paper around them.
  static let paperLevel = 232

  /// The same picture with the paper equally light everywhere, so that a shadow along one edge or
  /// cream-coloured paper changes nothing that follows.
  ///
  /// The light over a page changes slowly, and a printed tint begins at an edge. So the paper is taken to
  /// follow a smooth surface that fits most of the page, and what stands out from it is left standing out.
  static func evened(_ picture: Picture) -> Picture {
    let tile = max(8, Int(24 * picture.scale))
    let across = (picture.width + tile - 1) / tile
    let down = (picture.height + tile - 1) / tile
    var tiles: [(x: Double, y: Double, level: Double?)] = []
    for row in 0..<down {
      for column in 0..<across {
        tiles.append(
          (
            across > 1 ? Double(column) / Double(across - 1) * 2 - 1 : 0,
            down > 1 ? Double(row) / Double(down - 1) * 2 - 1 : 0,
            ground(
              of: picture, rows: row * tile..<min((row + 1) * tile, picture.height),
              columns: column * tile..<min((column + 1) * tile, picture.width))
          ))
      }
    }
    let surface = surface(through: tiles)
    var paper = tiles.map { tile in max(60, surface(tile.x, tile.y)) }
    // Folds and lamps leave marks no simple surface has. Where tiles differ from it only a little, they are
    // believed.
    let rest = zip(tiles, paper).map { tile, level in tile.level.flatMap { abs($0 - level) < 6 ? $0 - level : nil } }
    for row in 0..<down {
      for column in 0..<across {
        var sum = 0.0
        var count = 0.0
        for y in max(0, row - 1)...min(down - 1, row + 1) {
          for x in max(0, column - 1)...min(across - 1, column + 1) {
            if let value = rest[y * across + x] {
              sum += value
              count += 1
            }
          }
        }
        if count > 0 { paper[row * across + column] += sum / count }
      }
    }

    var pixels = picture.pixels
    for row in 0..<picture.height {
      let y = Float(row) / Float(tile) - 0.5
      let top = max(0, min(down - 1, Int(y.rounded(.down))))
      let bottom = min(down - 1, top + 1)
      let lower = max(0, min(1, y - Float(top)))
      func level(_ column: Int) -> Float {
        let x = min(across - 1, max(0, column))
        return Float(paper[top * across + x]) * (1 - lower) + Float(paper[bottom * across + x]) * lower
      }
      for tileColumn in 0..<across {
        // Between the middles of two tiles the paper changes evenly.
        let start = tileColumn * tile
        let end = min(start + tile, picture.width)
        let before = level(tileColumn - 1)
        let here = level(tileColumn)
        let after = level(tileColumn + 1)
        for column in start..<end {
          let x = (Float(column - start) + 0.5) / Float(tile) - 0.5
          let ground = x < 0 ? here + (before - here) * -x : here + (after - here) * x
          let at = row * picture.width + column
          pixels[at] = UInt8(max(0, min(255, Float(pixels[at]) * Float(paperLevel) / ground)))
        }
      }
    }
    return Picture(width: picture.width, height: picture.height, scale: picture.scale, pixels: pixels)
  }

  /// The middle grey of a tile without its ink, or nothing where it is mostly dark.
  private static func ground(of picture: Picture, rows: Range<Int>, columns: Range<Int>) -> Double? {
    var counts = [Int](repeating: 0, count: 256)
    var total = 0
    for row in stride(from: rows.lowerBound, to: rows.upperBound, by: 2) {
      for column in stride(from: columns.lowerBound, to: columns.upperBound, by: 2) {
        counts[Int(picture.pixels[row * picture.width + column])] += 1
        total += 1
      }
    }
    var seen = 0
    var lightest = 0
    for value in stride(from: 255, through: 0, by: -1) {
      seen += counts[value]
      if seen * 20 >= total {
        lightest = value
        break
      }
    }
    guard lightest > 110 else { return nil }
    let least = lightest * 4 / 5
    let light = counts[least...].reduce(0, +)
    seen = 0
    for value in least..<256 {
      seen += counts[value]
      if seen * 2 >= light { return Double(value) }
    }
    return nil
  }

  /// A gently bent surface through the levels most tiles agree on.
  private static func surface(
    through tiles: [(x: Double, y: Double, level: Double?)]
  ) -> (Double, Double) -> Double {
    let known = tiles.compactMap { tile in tile.level.map { (x: tile.x, y: tile.y, level: $0) } }
    let middle = Double(known.map { CGFloat($0.level) }.median)
    guard !known.isEmpty else { return { _, _ in 255 } }
    func terms(_ x: Double, _ y: Double) -> [Double] { [1, x, y, x * y, x * x, y * y] }
    var weights = [Double](repeating: 0, count: 6)
    weights[0] = middle
    var tolerance = 24.0
    // Each round trusts only what lies near the surface found by the last one.
    for _ in 0..<8 {
      var sums = [[Double]](repeating: [Double](repeating: 0, count: 7), count: 6)
      var count = 0
      for tile in known {
        let parts = terms(tile.x, tile.y)
        let expected = zip(parts, weights).reduce(0) { $0 + $1.0 * $1.1 }
        guard abs(tile.level - expected) < tolerance else { continue }
        count += 1
        for row in 0..<6 {
          for column in 0..<6 { sums[row][column] += parts[row] * parts[column] }
          sums[row][6] += parts[row] * tile.level
        }
      }
      guard count >= 20, let better = solve(sums) else { break }
      weights = better
      tolerance = max(4, tolerance * 0.7)
    }
    return { x, y in zip(terms(x, y), weights).reduce(0) { $0 + $1.0 * $1.1 } }
  }

  /// Solves six equations with six unknowns.
  private static func solve(_ equations: [[Double]]) -> [Double]? {
    var rows = equations
    let size = rows.count
    // A little stiffness keeps a page with hardly any paper from bending wildly.
    for index in 1..<size { rows[index][index] += 0.5 }
    for column in 0..<size {
      guard let pivot = (column..<size).max(by: { abs(rows[$0][column]) < abs(rows[$1][column]) }),
        abs(rows[pivot][column]) > 1e-9
      else { return nil }
      rows.swapAt(column, pivot)
      for row in 0..<size where row != column {
        let factor = rows[row][column] / rows[column][column]
        for place in column...size { rows[row][place] -= factor * rows[column][place] }
      }
    }
    return (0..<size).map { rows[$0][size] / rows[$0][$0] }
  }

  struct Patch {
    var columns: ClosedRange<Int>
    var rows: ClosedRange<Int>
    var count: Int
    /// The same without the few pixels of grain that stick out on each side.
    var core: (columns: ClosedRange<Int>, rows: ClosedRange<Int>)
    /// How much of the core is filled: nearly all of a box, much less of a word or a drawing.
    var coreFullness: CGFloat

    var width: Int { columns.count }
    var height: Int { rows.count }
    /// How much of its outline box it fills. A circle fills 0.79 of it.
    var fullness: CGFloat { CGFloat(count) / CGFloat(width * height) }

    /// Words in a box leave holes in it, so a box that may have some is allowed to be less full.
    func isBox(atLeast least: CGFloat) -> Bool {
      coreFullness > least && core.columns.count * 100 >= width * 80 && core.rows.count * 100 >= height * 80
    }

    func rect(scale: CGFloat, pageTop: CGFloat) -> CGRect {
      CGRect(
        x: CGFloat(core.columns.lowerBound) / scale, y: pageTop - CGFloat(core.rows.upperBound + 1) / scale,
        width: CGFloat(core.columns.count) / scale, height: CGFloat(core.rows.count) / scale)
    }
  }

  /// Boxes with an outline. `picture` has to be evened.
  static func outlined(in picture: Picture, watch: Watch) throws -> [Frame] {
    let (width, height, scale) = (picture.width, picture.height, picture.scale)
    let pageTop = CGFloat(height) / scale
    let least = Int(4.4 * scale)
    let most = width * height / 2
    // Little averaging, so that the smallest tick boxes stay open inside.
    let soft = boxBlur(
      boxBlur(picture.pixels, width, height, radius: 1, along: .rows), width, height, radius: 1, along: .columns)
    var frames: [Frame] = []
    for patch in try patches(soft, width, height, from: UInt8(paperLevel - 36), to: 255, least: least, watch: watch)
    where patch.width >= least && patch.height >= least && patch.width * patch.height < most {
      guard patch.fullness > 0.7, hasOutline(patch, soft, width, height, scale: scale) else { continue }
      let shape = CGFloat(patch.width) / CGFloat(patch.height)
      // The soft edge of the outline takes a little off the inside.
      let isRound =
        (0.72...0.84).contains(patch.fullness) && (0.88...1.14).contains(shape)
        && CGFloat(patch.width) >= 5.4 * scale && CGFloat(patch.width) <= 36 * scale
      if patch.isBox(atLeast: patch.width > Int(26 * scale) ? 0.8 : 0.94), !isRound || patch.fullness > 0.84 {
        frames.append(Frame(rect: patch.rect(scale: scale, pageTop: pageTop).insetBy(dx: -0.35, dy: -0.35)))
      } else if isRound {
        let rect = CGRect(
          x: CGFloat(patch.columns.lowerBound) / scale, y: pageTop - CGFloat(patch.rows.upperBound + 1) / scale,
          width: CGFloat(patch.width) / scale, height: CGFloat(patch.height) / scale)
        frames.append(Frame(rect: rect.insetBy(dx: -0.35, dy: -0.35), shape: .circle))
      }
    }
    return frames
  }

  // MARK: - Tinted boxes

  /// Boxes that differ from what is around them only by a tint: white squares on tinted paper, and pale
  /// panels. `picture` has to be evened.
  ///
  /// No single grey parts all tints from all papers, so several are tried. At the right one a box comes out
  /// as a clean rectangle, and the cleanest is kept.
  static func tinted(in picture: Picture, watch: Watch) throws -> (squares: [Frame], panels: [Frame]) {
    let (width, height, scale) = (picture.width, picture.height, picture.scale)
    let pageTop = CGFloat(height) / scale
    let most = width * height / 2
    func best(_ pixels: [UInt8], _ ranges: [ClosedRange<Int>], least: CGFloat) throws -> [CGRect] {
      let side = Int(least * scale)
      let found = try ranges.flatMap { range in
        try patches(
          pixels, width, height, from: UInt8(range.lowerBound), to: UInt8(range.upperBound), least: side, watch: watch
        )
        .filter { $0.width >= side && $0.height >= side && $0.width * $0.height < most && $0.isBox(atLeast: 0.94) }
      }
      let clean = found.sorted { $0.coreFullness > $1.coreFullness }.prefix(Limits.cells)
        .map { $0.rect(scale: scale, pageTop: pageTop) }
      let bands = Bands(clean) { $0 }
      var kept: [CGRect] = []
      for rect in clean {
        // A row of squares that have run together comes out clean too. The squares are what counts.
        var reach = rect.minX
        var parts = 0
        var covered: CGFloat = 0
        for part in bands.touching(rect).sorted(by: { $0.minX < $1.minX })
        where part.minX >= reach - 1 && part.maxX <= rect.maxX + 1 && part.width < rect.width * 0.7
          && abs(part.height - rect.height) < 2 && abs(part.midY - rect.midY) < 1.5
        {
          parts += 1
          covered += part.width
          reach = part.maxX
        }
        if parts >= 2, covered > rect.width * 0.6 { continue }
        if let same = kept.firstIndex(where: { $0.overlap(with: rect) > 0.7 * min($0.area, rect.area) }) {
          // At another grey, the same box can come out a little larger.
          if rect.area > kept[same].area, rect.area < kept[same].area * 1.4 { kept[same] = rect }
        } else {
          kept.append(rect)
        }
      }
      return kept
    }

    // Enough averaging for the grain to disappear, and little enough to keep narrow gaps open.
    var soft = picture.pixels
    for _ in 0..<2 {
      soft = boxBlur(boxBlur(soft, width, height, radius: 1, along: .rows), width, height, radius: 1, along: .columns)
    }
    // Panels are larger, so there is room for more averaging, which finds paler ones.
    var softer = soft
    for _ in 0..<2 {
      softer = boxBlur(
        boxBlur(softer, width, height, radius: 2, along: .rows), width, height, radius: 2, along: .columns)
    }
    var counts = [Int](repeating: 0, count: 256)
    for value in softer { counts[Int(value)] += 1 }
    let isWorthwhile = { (range: ClosedRange<Int>) in counts[range].reduce(0, +) * 400 > softer.count }

    // The lower ones are for white squares in a tinted panel on white paper.
    let lighter = [219, 223, 227, 234, 236, 238, 240, 242, 245].map { $0...255 }
    let darker = [229, 227, 225, 222, 218, 212].map { (paperLevel - 46)...$0 }
    let hasPanels = isWorthwhile((paperLevel - 46)...(paperLevel - 5))
    let hasWhite = isWorthwhile((paperLevel + 5)...255)
    let squares = hasPanels || hasWhite ? try best(soft, lighter, least: 4.4) : []
    let panels = hasPanels ? try best(softer, darker, least: 8.8) : []
    return (squares.map { Frame(rect: $0) }, panels.map { Frame(rect: $0, isShaded: true) })
  }

  /// Dark bands, such as those that carry a white heading. `picture` has to be evened.
  static func bands(in picture: Picture, watch: Watch) throws -> [Frame] {
    let (width, height, scale) = (picture.width, picture.height, picture.scale)
    // Averaging down the page takes away the lines that hang on a band and keeps the band.
    let soft = boxBlur(picture.pixels, width, height, radius: Int(1.6 * scale), along: .columns)
    return try patches(soft, width, height, from: 0, to: UInt8(paperLevel - 80), least: Int(6 * scale), watch: watch)
      .filter { CGFloat($0.width) > 60 * scale && CGFloat($0.height) < 60 * scale && $0.coreFullness > 0.55 }
      .map { Frame(rect: $0.rect(scale: scale, pageTop: CGFloat(height) / scale), isShaded: true) }
  }

  /// Whether a dark line runs around a patch. The white gaps between the bars of a graph have none,
  /// because what is beside them stays dark.
  private static func hasOutline(
    _ patch: Patch, _ pixels: [UInt8], _ width: Int, _ height: Int, scale: CGFloat
  ) -> Bool {
    let reach = max(2, Int(1.6 * scale))
    let beyond = max(reach, Int(4.2 * scale))
    let row = (patch.rows.lowerBound + patch.rows.upperBound) / 2
    let column = (patch.columns.lowerBound + patch.columns.upperBound) / 2
    let sides = [
      (-1, 0, patch.columns.lowerBound, row), (1, 0, patch.columns.upperBound, row),
      (0, -1, column, patch.rows.lowerBound), (0, 1, column, patch.rows.upperBound),
    ]
    let lines = sides.filter { dx, dy, x, y in
      func values(_ steps: ClosedRange<Int>) -> [UInt8] {
        steps.compactMap { step in
          let (a, b) = (x + dx * step, y + dy * step)
          return a >= 0 && a < width && b >= 0 && b < height ? pixels[b * width + a] : nil
        }
      }
      guard let darkest = values(1...reach).min(), darkest < paperLevel - 46 else { return false }
      return (values(reach...beyond).max() ?? 255) > paperLevel - 42
    }
    return lines.count >= 3
  }

  /// Connected areas whose grey lies in a range, without the very small ones.
  private static func patches(
    _ pixels: [UInt8], _ width: Int, _ height: Int, from low: UInt8, to high: UInt8, least: Int, watch: Watch
  ) throws -> [Patch] {
    struct Run {
      var row: Int32
      var lo: Int32
      var hi: Int32
    }
    var runs: [Run] = []
    var parent: [Int32] = []
    func root(_ index: Int32) -> Int32 {
      var index = index
      while parent[Int(index)] != index {
        parent[Int(index)] = parent[Int(parent[Int(index)])]
        index = parent[Int(index)]
      }
      return index
    }
    var before = 0..<0
    for row in 0..<height {
      if row.isMultiple(of: 256) { try watch.check() }
      let first = runs.count
      pixels.withUnsafeBufferPointer { pixels in
        let start = row * width
        var open = -1
        for column in 0..<width {
          let value = pixels[start + column]
          if value >= low && value <= high {
            if open < 0 { open = column }
          } else if open >= 0 {
            runs.append(Run(row: Int32(row), lo: Int32(open), hi: Int32(column - 1)))
            open = -1
          }
        }
        if open >= 0 { runs.append(Run(row: Int32(row), lo: Int32(open), hi: Int32(width - 1))) }
      }
      guard runs.count < 6_000_000 else { throw FormReadingError.tooComplex }
      for index in first..<runs.count { parent.append(Int32(index)) }
      var other = before.lowerBound
      for index in first..<runs.count {
        while other < before.upperBound, runs[other].hi < runs[index].lo { other += 1 }
        var touching = other
        while touching < before.upperBound, runs[touching].lo <= runs[index].hi {
          let a = root(Int32(index))
          let b = root(Int32(touching))
          if a != b { parent[Int(max(a, b))] = min(a, b) }
          touching += 1
        }
      }
      before = first..<runs.count
    }

    // Grain makes a great many tiny areas, so their outlines are kept in plain arrays, and only those large
    // enough to be boxes get a closer look.
    struct Outline {
      var lo: Int32 = .max
      var hi: Int32 = -1
      var top: Int32 = .max
      var bottom: Int32 = -1
    }
    var outlines = [Outline](repeating: Outline(), count: runs.count)
    for (index, run) in runs.enumerated() {
      let key = Int(root(Int32(index)))
      outlines[key].lo = min(outlines[key].lo, run.lo)
      outlines[key].hi = max(outlines[key].hi, run.hi)
      outlines[key].top = min(outlines[key].top, run.row)
      outlines[key].bottom = max(outlines[key].bottom, run.row)
    }
    var found: [Int32: (outline: Outline, members: [Int32])] = [:]
    for index in runs.indices {
      let key = root(Int32(index))
      let outline = outlines[Int(key)]
      guard outline.hi - outline.lo >= least, outline.bottom - outline.top >= least else { continue }
      found[key, default: (outline, [])].members.append(Int32(index))
    }
    return found.keys.sorted().compactMap { key in
      guard let (outline, members) = found[key] else { return nil }
      let columns = Int(outline.lo)...Int(outline.hi)
      let rows = Int(outline.top)...Int(outline.bottom)
      var count = 0
      var inRow = [Int](repeating: 0, count: rows.count)
      var changes = [Int](repeating: 0, count: columns.count + 1)
      for member in members {
        let run = runs[Int(member)]
        let length = Int(run.hi - run.lo) + 1
        count += length
        inRow[Int(run.row) - rows.lowerBound] += length
        changes[Int(run.lo) - columns.lowerBound] += 1
        changes[Int(run.hi) - columns.lowerBound + 1] -= 1
      }
      var depth = 0
      let inColumn = changes.dropLast().map { change in
        depth += change
        return depth
      }
      let core = (
        columns: Self.middle(of: Array(inColumn), from: columns.lowerBound, atLeast: rows.count / 2) ?? columns,
        rows: Self.middle(of: inRow, from: rows.lowerBound, atLeast: columns.count / 2) ?? rows
      )
      var inCore = 0
      for member in members {
        let run = runs[Int(member)]
        guard core.rows.contains(Int(run.row)) else { continue }
        inCore += max(0, min(Int(run.hi), core.columns.upperBound) - max(Int(run.lo), core.columns.lowerBound) + 1)
      }
      return Patch(
        columns: columns, rows: rows, count: count, core: core,
        coreFullness: CGFloat(inCore) / CGFloat(core.columns.count * core.rows.count))
    }
  }

  /// From the first to the last place where a count is high enough.
  private static func middle(of counts: [Int], from start: Int, atLeast least: Int) -> ClosedRange<Int>? {
    guard let first = counts.firstIndex(where: { $0 >= least }), let last = counts.lastIndex(where: { $0 >= least })
    else { return nil }
    return (start + first)...(start + last)
  }
}
