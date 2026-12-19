import CoreGraphics

/// Finds lines and boxes in the picture of a scanned page.
///
/// A printed line is a thin ridge: darker than the paper a little way above it and a little way below.
/// Letters and shadows aren't, at least not for long, so this works on grey, grainy paper.
enum ScanReader {
  // MARK: - Straightening

  /// The grey of the paper, so the corners left empty by straightening can be filled with it.
  static func paper(of picture: Picture) -> UInt8 {
    var counts = [Int](repeating: 0, count: 256)
    for value in picture.pixels { counts[Int(value)] += 1 }
    var seen = 0
    for value in 0..<256 {
      seen += counts[value]
      if seen * 5 >= picture.pixels.count * 3 { return UInt8(value) }
    }
    return 255
  }

  /// How far the page was turned when it was scanned, counterclockwise in radians, up to four degrees.
  static func angle(of small: Picture, watch: Watch) throws -> CGFloat {
    let points = edgePoints(small)
    guard points.count > 200 else { return 0 }

    func sharpness(_ degrees: CGFloat) -> Double {
      let slope = Float(tan(degrees * .pi / 180))
      let offset = Float(small.width) * abs(slope) + 2
      // Half-pixel rows, so that a small turn still moves points from one row to another.
      var rows = [Int32](repeating: 0, count: Int((Float(small.height) + offset * 2) * 2) + 4)
      for point in points { rows[Int((point.y + point.x * slope + offset) * 2)] += 1 }
      return rows.reduce(0) { $0 + Double($1) * Double($1) }
    }
    func best(around middle: CGFloat, reach: CGFloat, step: CGFloat) -> (CGFloat, Double) {
      var found = (middle, -1.0)
      var at = middle - reach
      while at <= middle + reach + step / 2 {
        let value = sharpness(at)
        if value > found.1 { found = (at, value) }
        at += step
      }
      return found
    }
    let rough = best(around: 0, reach: 4.2, step: 0.15)
    try watch.check()
    let fine = best(around: rough.0, reach: 0.15, step: 0.015)
    // Rows are counted from the top, which turns the sign around.
    return abs(fine.0) < 0.03 || fine.1 < sharpness(0) * 1.02 ? 0 : fine.0 * .pi / 180
  }

  /// Places where dark turns to light going down: the feet of letters and the lower edges of lines.
  private static func edgePoints(_ picture: Picture) -> [SIMD2<Float>] {
    let soft = boxBlur(picture.pixels, picture.width, picture.height, radius: 1, along: .rows)
    var points: [SIMD2<Float>] = []
    let step = 2
    for row in stride(from: 0, to: picture.height - step, by: 1) {
      let here = row * picture.width
      for column in 0..<picture.width
      where Int(soft[here + step * picture.width + column]) - Int(soft[here + column]) > 45 {
        points.append(SIMD2(Float(column), Float(row)))
      }
      // A photograph can be all edges. A sample says as much.
      if points.count > 600_000 { break }
    }
    return points
  }

  // MARK: - Lines

  static func shapes(in picture: Picture, watch: Watch) throws -> Shapes {
    var shapes = Shapes()
    let scale = picture.scale
    let pageTop = CGFloat(picture.height) / scale

    for run in try ridges(picture.pixels, picture.width, picture.height, scale: scale, least: 4.6, watch: watch) {
      shapes.level.append(
        Rule(
          lo: CGFloat(run.lo) / scale, hi: CGFloat(run.hi) / scale, near: pageTop - run.far / scale,
          far: pageTop - run.near / scale, source: .scanned,
          isBroken: run.isBroken, isSeparate: run.isSeparate, isSolid: run.isSolid, slope: -run.slope))
    }
    try watch.check()
    let turned = transposed(picture.pixels, picture.width, picture.height)
    // The walls of an open comb are often no higher than this.
    for run in try ridges(turned, picture.height, picture.width, scale: scale, least: 3.2, watch: watch) {
      shapes.upright.append(
        Rule(
          lo: pageTop - CGFloat(run.hi) / scale, hi: pageTop - CGFloat(run.lo) / scale, near: run.near / scale,
          far: run.far / scale, source: .scanned, slope: 0))
    }
    guard shapes.count <= Limits.shapes else { throw FormReadingError.tooComplex }
    return shapes
  }

  private struct Ridge {
    var lo: Int
    var hi: Int
    /// Upper and lower edge halfway along, in pixels from the top.
    var near: CGFloat
    var far: CGFloat
    var slope: CGFloat
    /// Printed as dots or short dashes.
    var isBroken: Bool
    var isSeparate = false
    var isSolid = true
  }

  /// Pixels next to each other in one row.
  struct Run {
    var row: Int
    var lo: Int
    var hi: Int
  }

  struct RunGroup {
    var lo: Int
    var hi: Int
    var top: Int
    var bottom: Int
    var members: [Int] = []
  }

  /// Puts together runs that touch in neighbouring rows. They have to be sorted by row and then by place.
  static func joined(_ runs: [Run], gap: Int) -> [RunGroup] {
    var parent = Array(runs.indices)
    func root(_ index: Int) -> Int {
      var index = index
      while parent[index] != index {
        parent[index] = parent[parent[index]]
        index = parent[index]
      }
      return index
    }
    var before = 0..<0
    var index = 0
    while index < runs.count {
      let row = runs[index].row
      var end = index
      while end < runs.count, runs[end].row == row { end += 1 }
      if let first = before.first, runs[first].row == row - 1 {
        var other = before.lowerBound
        for current in index..<end {
          while other < before.upperBound, runs[other].hi + gap < runs[current].lo { other += 1 }
          var touching = other
          while touching < before.upperBound, runs[touching].lo <= runs[current].hi + gap {
            parent[root(current)] = root(touching)
            touching += 1
          }
        }
      }
      before = index..<end
      index = end
    }
    var groups: [Int: RunGroup] = [:]
    for (index, run) in runs.enumerated() {
      let key = root(index)
      var group = groups[key] ?? RunGroup(lo: run.lo, hi: run.hi, top: run.row, bottom: run.row)
      group.lo = min(group.lo, run.lo)
      group.hi = max(group.hi, run.hi)
      group.top = min(group.top, run.row)
      group.bottom = max(group.bottom, run.row)
      group.members.append(index)
      groups[key] = group
    }
    return groups.keys.sorted().compactMap { groups[$0] }
  }

  /// Long thin dark lines that run along the rows of a picture.
  private static func ridges(
    _ pixels: [UInt8], _ width: Int, _ height: Int, scale: CGFloat, least: CGFloat, watch: Watch
  ) throws -> [Ridge] {
    let reach = max(2, Int((1.7 * scale).rounded()))
    guard width > 8, height > reach * 2 + 2 else { return [] }
    // Averaging along the line leaves the line alone and takes the grain out of everything else.
    let soft = boxBlur(pixels, width, height, radius: max(1, Int((1.1 * scale).rounded())), along: .rows)
    let contrast = Int32(13)
    let shortest = max(6, Int(least * scale))
    let gap = max(2, Int(1.3 * scale))

    var runs: [Run] = []
    soft.withUnsafeBufferPointer { soft in
      for row in reach..<(height - reach) {
        let here = row * width
        let above = here - reach * width
        let below = here + reach * width
        var start = -1
        var last = -1
        for column in 0..<width {
          let value = Int32(soft[here + column])
          let ground = min(Int32(soft[above + column]), Int32(soft[below + column]))
          // Between white letters on a dark band there are dark lines too, but no paper beside them.
          if ground - value > contrast, ground > paperLevel - 65 {
            if start < 0 { start = column }
            last = column
          } else if start >= 0, column - last > gap {
            if last - start + 1 >= shortest { runs.append(Run(row: row, lo: start, hi: last + 1)) }
            start = -1
          }
        }
        if start >= 0, last - start + 1 >= shortest { runs.append(Run(row: row, lo: start, hi: last + 1)) }
      }
    }
    try watch.check()
    guard runs.count <= 400_000 else { throw FormReadingError.tooComplex }

    let groups = joined(runs, gap: gap)
    let thickest = 2.8 * scale
    return groups.flatMap { group -> [Ridge] in
      let length = group.hi - group.lo
      let tall = CGFloat(group.bottom - group.top + 1)
      // A long line may climb a little. A short one that is as tall as this is part of a letter.
      guard tall <= thickest + CGFloat(length) * 0.012, CGFloat(length) >= tall * 1.6,
        let ridge = measured(group.lo, group.hi, group.top, group.bottom, pixels, width, height, scale: scale)
      else { return [] }
      return pieces(of: ridge, pixels, width, height, scale: scale)
    }
  }

  /// Fits a straight line through the darkest part of a ridge and finds its edges.
  private static func measured(
    _ lo: Int, _ hi: Int, _ top: Int, _ bottom: Int, _ pixels: [UInt8], _ width: Int, _ height: Int, scale: CGFloat
  ) -> Ridge? {
    let margin = max(2, Int((1.5 * scale).rounded()))
    let first = max(0, top - margin)
    let last = min(height - 1, bottom + margin)
    let step = max(1, (hi - lo) / 240)
    let block = max(1, min(step * 2, Int(scale * 2)))
    var along: [CGFloat] = []
    var middles: [CGFloat] = []
    var heights: [CGFloat] = []
    var column = lo
    while column + block <= hi {
      var values = [CGFloat](repeating: 0, count: last - first + 1)
      for row in first...last {
        var sum = 0
        for at in column..<(column + block) { sum += Int(pixels[row * width + at]) }
        values[row - first] = CGFloat(sum) / CGFloat(block)
      }
      let paper = values.max() ?? 255
      let darkest = values.min() ?? 0
      if paper - darkest > 12, let place = values.firstIndex(of: darkest) {
        // Only the ridge itself, so words that stand on the line don't pull it up.
        var total: CGFloat = 0
        var weighted: CGFloat = 0
        for row in max(0, place - margin)...min(values.count - 1, place + margin) {
          let dark = max(0, paper - values[row] - (paper - darkest) * 0.18)
          total += dark
          weighted += dark * (CGFloat(row + first) + 0.5)
        }
        along.append(CGFloat(column) + CGFloat(block) / 2)
        middles.append(weighted / total)
        heights.append(total / max(1, (paper - darkest) * 0.82))
      }
      column += step
    }
    guard along.count >= 2 else { return nil }
    let thick = min(heights.median, 2.8 * scale)

    // The middle value of the slopes ignores the columns where a word touches the line.
    let half = along.count / 2
    let slopes = (0..<half).map {
      (middles[$0 + along.count - half] - middles[$0]) / max(1, along[$0 + along.count - half] - along[$0])
    }
    let isLong = CGFloat(hi - lo) > 40 * scale
    let slope = isLong ? slopes.median : 0
    let centre = CGFloat(lo + hi) / 2
    let middle = zip(along, middles).map { $1 - slope * ($0 - centre) }.median
    let isBroken = isDotted(lo, hi, at: middle, slope: slope, from: centre, pixels, width, height, scale: scale)
    return Ridge(lo: lo, hi: hi, near: middle - thick / 2, far: middle + thick / 2, slope: slope, isBroken: isBroken)
  }

  /// Averaging closes small gaps. Where a ridge really is a row of separate lines, such as one for each
  /// letter of a name, this takes it apart again.
  private static func pieces(of found: Ridge, _ pixels: [UInt8], _ width: Int, _ height: Int, scale: CGFloat) -> [Ridge]
  {
    var ridge = found
    guard !ridge.isBroken, CGFloat(ridge.hi - ridge.lo) > 5 * scale else { return [ridge] }
    let middle = (ridge.near + ridge.far) / 2
    let centre = CGFloat(ridge.lo + ridge.hi) / 2
    var values: [Int] = []
    for column in ridge.lo..<ridge.hi {
      let row = Int(middle + ridge.slope * (CGFloat(column) - centre))
      guard row >= 1, row < height - 1 else { return [ridge] }
      let at = row * width + column
      values.append((Int(pixels[at - width]) + Int(pixels[at]) * 2 + Int(pixels[at + width])) / 4)
    }
    let sorted = values.sorted()
    let dark = sorted[sorted.count / 4]
    let limit = dark + (paperLevel - dark) * 3 / 5
    // Averaging also makes every line a little longer than it is.
    if let first = values.firstIndex(where: { $0 < limit }), let last = values.lastIndex(where: { $0 < limit }),
      last > first
    {
      ridge.hi = ridge.lo + last + 1
      ridge.lo += first
      values = Array(values[first...last])
    }
    ridge.isSolid = values.count { $0 < limit } * 100 >= values.count * 90
    let least = Int(1.4 * scale)
    var parts: [Range<Int>] = []
    var start = 0
    var light = 0
    for (index, value) in values.enumerated() {
      light = value > limit ? light + 1 : 0
      if light == least, index - light + 1 > start { parts.append(start..<(index - light + 1)) }
      if light >= least { start = index + 1 }
    }
    if start < values.count { parts.append(start..<values.count) }
    let lengths = parts.map { CGFloat($0.count) / scale }
    // Anything else is one line with worn places in it.
    guard parts.count >= 2, let longest = lengths.max(), let shortest = lengths.min(), shortest > 5, longest < 30,
      longest - shortest < 2.5
    else { return [ridge] }
    return parts.map { part in
      var piece = ridge
      piece.lo = ridge.lo + part.lowerBound
      piece.hi = ridge.lo + part.upperBound
      piece.isSeparate = true
      piece.isSolid = true
      return piece
    }
  }

  /// Whether the ink along a line comes and goes as regularly as it does in a row of dots.
  private static func isDotted(
    _ lo: Int, _ hi: Int, at middle: CGFloat, slope: CGFloat, from centre: CGFloat, _ pixels: [UInt8], _ width: Int,
    _ height: Int, scale: CGFloat
  ) -> Bool {
    var values: [Int] = []
    for column in lo..<hi {
      let row = Int(middle + slope * (CGFloat(column) - centre))
      guard row >= 1, row < height - 1 else { return false }
      let at = row * width + column
      values.append((Int(pixels[at - width]) + Int(pixels[at]) * 2 + Int(pixels[at + width])) / 4)
    }
    guard values.count > Int(7 * scale) else { return false }
    let sorted = values.sorted()
    let dark = sorted[sorted.count / 20]
    let light = sorted[sorted.count - 1 - sorted.count / 20]
    guard light - dark > 50 else { return false }
    var changes = 0
    var isDark = values[0] < (light + dark) / 2
    for value in values where isDark ? value > dark + (light - dark) * 3 / 5 : value < dark + (light - dark) * 2 / 5 {
      isDark.toggle()
      changes += 1
    }
    // Dots and dashes repeat at least every eight points or so.
    return changes >= 3 && CGFloat(changes) / 2 > CGFloat(values.count) / scale / 8
  }

  private static func transposed(_ pixels: [UInt8], _ width: Int, _ height: Int) -> [UInt8] {
    var result = [UInt8](repeating: 0, count: pixels.count)
    let block = 64
    pixels.withUnsafeBufferPointer { source in
      result.withUnsafeMutableBufferPointer { target in
        for top in stride(from: 0, to: height, by: block) {
          for left in stride(from: 0, to: width, by: block) {
            for row in top..<min(top + block, height) {
              for column in left..<min(left + block, width) {
                target[column * height + row] = source[row * width + column]
              }
            }
          }
        }
      }
    }
    return result
  }
}
