import CoreGraphics

/// The page drawn in grey, used to check what can really be seen and to read scans.
struct Picture {
  let width: Int
  let height: Int
  let scale: CGFloat
  /// Row by row from the top, 0 is black.
  private(set) var pixels: [UInt8]
  /// How far a pixel may be from its surroundings before it counts as ink.
  private(set) var tolerance = 20

  init(width: Int, height: Int, scale: CGFloat, pixels: [UInt8]) {
    self.width = width
    self.height = height
    self.scale = scale
    self.pixels = pixels
  }

  /// Draws only what is printed on the page. Form fields and notes are left out.
  /// `paper` is the grey to put around a crooked scan, so that its edges don't look like shapes.
  init(
    _ page: CGPDFPage, in space: PageSpace, pixelsPerPoint: CGFloat = Limits.pixelsPerPoint, paper: UInt8 = 255
  ) throws {
    scale = Self.scale(for: space.size, pixelsPerPoint: pixelsPerPoint)
    width = max(1, Int((space.size.width * scale).rounded(.up)))
    height = max(1, Int((space.size.height * scale).rounded(.up)))
    pixels = [UInt8](repeating: paper, count: width * height)
    let size = (width, height, scale)
    let isDrawn = pixels.withUnsafeMutableBytes { bytes in
      guard
        let context = CGContext(
          data: bytes.baseAddress, width: size.0, height: size.1, bitsPerComponent: 8, bytesPerRow: size.0,
          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return false }
      // Smoothing thickens letters and lines, which would move the edges measured here.
      context.setShouldSmoothFonts(false)
      context.interpolationQuality = .high
      // The last row of pixels may be cut off, so the page hangs from the top edge.
      context.translateBy(x: 0, y: CGFloat(size.1) - space.size.height * size.2)
      context.scaleBy(x: size.2, y: size.2)
      context.concatenate(space.fromPage)
      context.drawPDFPage(page)
      return true
    }
    guard isDrawn else { throw FormReadingError.couldNotDraw }
  }

  /// Huge pages get fewer pixels for each point instead of more memory.
  static func scale(for size: CGSize, pixelsPerPoint: CGFloat) -> CGFloat {
    let wanted = size.width * size.height * pixelsPerPoint * pixelsPerPoint
    return pixelsPerPoint * min(1, (Limits.pixels / max(wanted, 1)).squareRoot())
  }

  /// In points.
  var size: CGSize { CGSize(width: CGFloat(width) / scale, height: CGFloat(height) / scale) }

  var image: CGImage? {
    guard let data = CFDataCreate(nil, pixels, pixels.count), let provider = CGDataProvider(data: data) else {
      return nil
    }
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }

  /// The same picture with grain averaged away, and a tolerance for what is left of it.
  func smoothed() -> Picture {
    var copy = self
    copy.pixels = boxBlur(
      boxBlur(pixels, width, height, radius: 1, along: .rows), width, height, radius: 1, along: .columns)
    copy.tolerance = 34
    return copy
  }

  /// The same picture where a letterhead or a crest behind everything doesn't count as ink.
  func overBackdrop() -> Picture {
    var copy = self
    copy.tolerance = 60
    return copy
  }

  // MARK: - Looking at an area

  struct Area {
    var columns: Range<Int>
    var rows: Range<Int>
    var count: Int { columns.count * rows.count }
  }

  /// The pixels whose middles lie in an area of the page.
  func area(_ rect: CGRect) -> Area? {
    let top = CGFloat(height) / scale
    guard rect.width > 0, rect.height > 0, rect.minX.isFinite, rect.minY.isFinite else { return nil }
    // Pages can hold letters larger than any number of pixels, so places are cut off before they are counted.
    func pixel(_ place: CGFloat, _ last: Int) -> Int {
      Int(max(0, min(CGFloat(last), place * scale)).rounded())
    }
    let x0 = pixel(rect.minX, width)
    let x1 = pixel(rect.maxX, width)
    let y0 = pixel(top - rect.maxY, height)
    let y1 = pixel(top - rect.minY, height)
    guard x0 < x1, y0 < y1 else { return nil }
    return Area(columns: x0..<x1, rows: y0..<y1)
  }

  struct Look {
    /// The most common grey.
    var ground: Int
    /// The share of pixels that differ from it.
    var ink: CGFloat
  }

  func look(at rect: CGRect) -> Look? {
    guard let area = area(rect) else { return nil }
    var counts = [Int](repeating: 0, count: 256)
    pixels.withUnsafeBufferPointer { pixels in
      for row in area.rows {
        let start = row * width
        for column in area.columns { counts[Int(pixels[start + column])] += 1 }
      }
    }
    var seen = 0
    var ground = 255
    for (value, count) in counts.enumerated() {
      seen += count
      if seen * 2 >= area.count {
        ground = value
        break
      }
    }
    let low = max(0, ground - tolerance)
    let high = min(255, ground + tolerance)
    let plain = counts[low...high].reduce(0, +)
    return Look(ground: ground, ink: CGFloat(area.count - plain) / CGFloat(area.count))
  }

  /// Nothing to see in the area except its own even colour.
  func isEmpty(_ rect: CGRect, allowing share: CGFloat = 0.004) -> Bool {
    guard let look = look(at: rect) else { return true }
    return look.ink <= share
  }

  /// Whether a level line can really be seen: it may be white on white, covered or on a hidden layer.
  func shows(level rule: Rule) -> Bool {
    let reach = max(rule.thickness / 2, 0) + 1.2
    let band = CGRect(x: rule.lo, y: rule.across - reach, width: rule.length, height: reach * 2)
    guard let area = area(band), area.columns.count >= 2, area.rows.count >= 2 else { return true }
    // Dots and dashes leave gaps, so it is enough to see something every few points along the way.
    let stretch = max(1, Int(5 * scale))
    var seen = 0
    var looked = 0
    for start in stride(from: area.columns.lowerBound, to: area.columns.upperBound, by: stretch) {
      looked += 1
      search: for column in start..<min(start + stretch, area.columns.upperBound) {
        var low = 255
        var high = 0
        for row in area.rows {
          let value = Int(pixels[row * width + column])
          low = min(low, value)
          high = max(high, value)
        }
        if high - low >= 8 {
          seen += 1
          break search
        }
      }
    }
    return seen * 2 >= looked
  }

  /// How much darker a scanned line is than the paper below it, at one place along it. The paper above doesn't count,
  /// because that is where words stand.
  private func contrast(of rule: Rule, at x: CGFloat) -> CGFloat {
    let half = max(0.4, min(0.8, rule.thickness / 2))
    let y = rule.across + rule.slope * (x - (rule.lo + rule.hi) / 2)
    guard let line = mean(CGRect(x: x - 0.7, y: y - half, width: 1.4, height: half * 2)),
      let paper = mean(CGRect(x: x - 0.7, y: y - half - 2.6, width: 1.4, height: 1.4))
    else { return 0 }
    return paper - line
  }

  private func usualContrast(of rule: Rule) -> CGFloat {
    (1...7).map { contrast(of: rule, at: rule.lo + rule.length * CGFloat($0) / 8) }.median
  }

  /// The parts of a scanned line between the words that stand in it. In `Fait à ____, le ____` the feet of the letters
  /// are as high as the lines, so that all of them look like one. Below words that are written on a line, the line goes
  /// on from end to end.
  func parted(_ rule: Rule, by words: Bands<Word>) -> [Rule] {
    guard rule.source == .scanned, rule.length > 30 else { return [rule] }
    let least = max(5, usualContrast(of: rule) * 0.4)
    var parts = [rule]
    for word in words.touching(rule.levelRect().insetBy(dx: 0, dy: -3)).sorted(by: { $0.rect.minX < $1.rect.minX }) {
      let rect = word.rect
      let y = rule.across + rule.slope * (rect.midX - (rule.lo + rule.hi) / 2)
      let height = (y - rect.minY) / max(1, rect.height)
      guard rect.width > 2, rect.height > 4, rect.maxX > rule.lo + 1, rect.minX < rule.hi - 1,
        word.text.contains(where: { $0.isLetter || $0.isNumber })
      else { continue }
      if rule.isBroken {
        guard (0.05...0.3).contains(height) else { continue }
      } else {
        guard (-0.15...0.3).contains(height) else { continue }
        let places = stride(from: max(rect.minX, rule.lo) + 0.7, to: min(rect.maxX, rule.hi) - 0.3, by: 0.7)
        let (all, dark) = places.reduce((0, 0)) { ($0.0 + 1, $0.1 + (contrast(of: rule, at: $1) >= least ? 1 : 0)) }
        guard all > 2, dark * 100 < all * 85 else { continue }
      }
      guard var last = parts.popLast() else { break }
      var rest = last
      last.hi = min(last.hi, rect.minX - 0.5)
      rest.lo = max(rest.lo, rect.maxX + 0.5)
      parts += [last, rest].filter { $0.length >= 12 }
      if parts.last?.hi != rule.hi { break }
    }
    // The height of a line is measured halfway along.
    return parts.map { part in
      let shift = rule.slope * ((part.lo + part.hi) - (rule.lo + rule.hi)) / 2
      var part = part
      (part.near, part.far) = (part.near + shift, part.far + shift)
      return part
    }
  }

  /// Follows a scanned line past both ends. Writing that touches a line hides it from the search for
  /// lines, and what is left over would look like a shorter line that is still empty.
  func continued(_ rule: Rule, under words: Bands<Word>) -> Rule {
    guard rule.source == .scanned, rule.isSolid, !rule.isBroken, !rule.isSeparate, rule.length >= 12 else {
      return rule
    }
    let middle = (rule.lo + rule.hi) / 2
    let least = max(5, usualContrast(of: rule) * 0.4)
    func end(from start: CGFloat, step: CGFloat) -> CGFloat {
      var last = start
      var at = start
      while at > 0, at < CGFloat(width) / scale {
        at += step
        if contrast(of: rule, at: at) >= least { last = at }
        guard abs(at - last) >= 1.6 else { continue }
        // Tails of letters hide more of a line than that, but only where there are letters.
        let y = rule.across + rule.slope * (at - middle)
        let isHidden = words.touching(CGRect(x: at, y: y, width: 0.1, height: 3)).contains {
          $0.baseline > y - 2 && $0.baseline < y + 6
        }
        if !isHidden || abs(at - last) > 9 { break }
      }
      return last
    }
    var rule = rule
    let lo = end(from: rule.lo, step: -1)
    let hi = end(from: rule.hi, step: 1)
    // Less than this is only the soft edge of the scan.
    if rule.lo - lo > 6 { rule.lo = lo }
    if hi - rule.hi > 6 { rule.hi = hi }
    return rule
  }

  /// Whether a small shape has some space on either side. The letters of a word stand closer together than
  /// a tick box and the words next to it.
  func isApart(_ rect: CGRect, by space: CGFloat = 2.6) -> Bool {
    [rect.minX - space, rect.maxX + 1.3].allSatisfy { x in
      isEmpty(CGRect(x: x, y: rect.minY + 1, width: space - 1.3, height: rect.height - 2), allowing: 0.1)
    }
  }

  func isFreeOnOneSide(_ rect: CGRect, by space: CGFloat) -> Bool {
    [rect.minX - space, rect.maxX + 1.3].contains { x in
      isEmpty(CGRect(x: x, y: rect.minY + 1, width: space - 1.3, height: rect.height - 2), allowing: 0.03)
    }
  }

  func mean(_ rect: CGRect) -> CGFloat? {
    guard let area = area(rect) else { return nil }
    var sum = 0
    for row in area.rows { for column in area.columns { sum += Int(pixels[row * width + column]) } }
    return CGFloat(sum) / CGFloat(area.count)
  }

  // MARK: - Measuring letters

  /// The bottom and top of the ink in an area that holds one line of underscores or dots.
  func inkEdges(in rect: CGRect) -> (bottom: CGFloat, top: CGFloat)? {
    guard let area = area(rect), let look = look(at: rect) else { return nil }
    var rows: [CGFloat] = []
    for row in area.rows {
      var dark = 0
      for column in area.columns { dark += max(0, look.ground - Int(pixels[row * width + column])) }
      rows.append(CGFloat(dark) / CGFloat(area.columns.count))
    }
    guard let peak = rows.max(), peak >= 4, let at = rows.firstIndex(of: peak) else { return nil }
    var first = at
    var last = at
    while first > 0, rows[first - 1] > peak * 0.06 { first -= 1 }
    while last + 1 < rows.count, rows[last + 1] > peak * 0.06 { last += 1 }
    // The outer rows are only partly covered, and how dark they are says how much.
    let pageTop = CGFloat(height) / scale
    let top = CGFloat(area.rows.lowerBound + first) + (first == at ? 0 : 1 - min(1, rows[first] / peak))
    let bottom = CGFloat(area.rows.lowerBound + last + 1) - (last == at ? 0 : 1 - min(1, rows[last] / peak))
    return (pageTop - bottom / scale, pageTop - top / scale)
  }

  /// The inside of a hollow square printed somewhere in `rect`, and nothing if there is anything else.
  func hollowSquare(in rect: CGRect) -> CGRect? {
    guard let area = area(rect), let look = look(at: rect) else { return nil }
    let threshold = look.ground - 60
    func isInk(_ column: Int, _ row: Int) -> Bool { Int(pixels[row * width + column]) < threshold }
    var x0 = Int.max
    var x1 = -1
    var y0 = Int.max
    var y1 = -1
    for row in area.rows {
      for column in area.columns where isInk(column, row) {
        x0 = min(x0, column)
        x1 = max(x1, column)
        y0 = min(y0, row)
        y1 = max(y1, row)
      }
    }
    let side = CGFloat(max(x1 - x0, y1 - y0) + 1)
    guard x1 > x0, y1 > y0, side >= 4 * scale, CGFloat(min(x1 - x0, y1 - y0) + 1) >= side * 0.75 else { return nil }
    let reach = max(1, Int(side * 0.22))
    for row in (y0 + reach)..<max(y0 + reach, y1 - reach) {
      for column in (x0 + reach)..<max(x0 + reach, x1 - reach) where isInk(column, row) { return nil }
    }
    // Each side has to be printed from corner to corner. That rules out D, O and 0.
    func isDrawn(_ along: ClosedRange<Int>, _ at: (Int, Int) -> (Int, Int)) -> Bool {
      let drawn = along.filter { step in (0..<reach).contains { isInk(at(step, $0).0, at(step, $0).1) } }
      return CGFloat(drawn.count) >= CGFloat(along.count) * 0.92
    }
    guard isDrawn(x0...x1, { ($0, y0 + $1) }), isDrawn(x0...x1, { ($0, y1 - $1) }),
      isDrawn(y0...y1, { (x0 + $1, $0) }), isDrawn(y0...y1, { (x1 - $1, $0) })
    else { return nil }
    let cornersAreSharp = [(x0, y0, 1, 1), (x1, y0, -1, 1), (x0, y1, 1, -1), (x1, y1, -1, -1)].allSatisfy { corner in
      let near = max(1, Int(side * 0.12))
      return (0..<near).contains { isInk(corner.0 + corner.2 * $0, corner.1 + corner.3 * $0) }
    }
    guard cornersAreSharp else { return nil }
    let pageTop = CGFloat(height) / scale
    let outer = CGRect(
      x: CGFloat(x0) / scale, y: pageTop - CGFloat(y1 + 1) / scale, width: CGFloat(x1 - x0 + 1) / scale,
      height: CGFloat(y1 - y0 + 1) / scale)
    let wall = max(0.4, side / scale * 0.07)
    return outer.insetBy(dx: wall, dy: wall)
  }
}

enum BlurDirection {
  case rows, columns
}

/// The mean of each pixel and its neighbours in one direction.
func boxBlur(_ source: [UInt8], _ width: Int, _ height: Int, radius: Int, along direction: BlurDirection) -> [UInt8] {
  guard radius > 0, width > 0, height > 0, source.count >= width * height else { return source }
  var result = [UInt8](repeating: 0, count: width * height)
  let span = Int32(radius * 2 + 1)
  source.withUnsafeBufferPointer { source in
    result.withUnsafeMutableBufferPointer { result in
      switch direction {
      case .rows:
        for row in 0..<height {
          let start = row * width
          var sum = Int32(source[start]) * Int32(radius + 1)
          for step in 0..<radius { sum += Int32(source[start + min(step, width - 1)]) }
          for column in 0..<width {
            sum += Int32(source[start + min(column + radius, width - 1)])
            if column > 0 {
              sum -= Int32(source[start + max(column - radius - 1, 0)])
            } else {
              sum -= Int32(source[start])
            }
            result[start + column] = UInt8(truncatingIfNeeded: sum / span)
          }
        }
      case .columns:
        var sums = [Int32](repeating: 0, count: width)
        for column in 0..<width {
          sums[column] = Int32(source[column]) * Int32(radius)
          for step in 0...radius { sums[column] += Int32(source[min(step, height - 1) * width + column]) }
        }
        sums.withUnsafeMutableBufferPointer { sums in
          for row in 0..<height {
            if row > 0 {
              let coming = min(row + radius, height - 1) * width
              let going = max(row - radius - 1, 0) * width
              for column in 0..<width { sums[column] += Int32(source[coming + column]) - Int32(source[going + column]) }
            }
            let start = row * width
            for column in 0..<width { result[start + column] = UInt8(truncatingIfNeeded: sums[column] / span) }
          }
        }
      }
    }
  }
  return result
}
