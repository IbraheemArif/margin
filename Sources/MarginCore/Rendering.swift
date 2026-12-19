import CoreGraphics
import Foundation

/// A page as someone sees it, for measuring. Places are in points from the bottom left.
///
/// It shares no code with the pictures that go into a copy, so a mistake there isn't made here too.
final class Rendering {
  let scale: CGFloat
  let size: CGSize
  private let context: CGContext
  private let pixels: UnsafeMutablePointer<UInt8>
  private var width: Int { context.width }
  private var height: Int { context.height }

  init?(
    size: CGSize, scale: CGFloat,
    on paper: CGColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1),
    drawing: (CGContext) -> Void
  ) {
    let (wide, high) = ((size.width * scale).rounded(), (size.height * scale).rounded())
    guard wide >= 1, high >= 1, wide * high <= 30_000_000,
      let context = CGContext(
        data: nil, width: Int(wide), height: Int(high), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
      let memory = context.data
    else { return nil }
    self.size = size
    self.scale = scale
    self.context = context
    pixels = memory.assumingMemoryBound(to: UInt8.self)
    context.setFillColor(paper)
    context.fill(CGRect(x: 0, y: 0, width: wide, height: high))
    context.saveGState()
    context.scaleBy(x: wide / size.width, y: high / size.height)
    drawing(context)
    context.restoreGState()
    context.flush()
  }

  /// The same page with fewer pixels. Drawing the page again would take far longer.
  func smaller(_ scale: CGFloat) -> Rendering? {
    guard let picture = context.makeImage() else { return nil }
    return Rendering(size: size, scale: scale) { context in
      context.interpolationQuality = .high
      context.draw(picture, in: CGRect(origin: .zero, size: size))
    }
  }

  typealias Colour = (red: Int, green: Int, blue: Int)

  private func colour(_ column: Int, _ row: Int) -> Colour {
    let pixel = pixels + (height - 1 - row) * context.bytesPerRow + column * 4
    return (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
  }

  /// The pixels that lie in `area`: only whole ones, or every one it touches.
  private func span(_ area: CGRect, wholeOnly: Bool) -> (columns: Range<Int>, rows: Range<Int>) {
    func range(_ low: CGFloat, _ high: CGFloat, _ limit: Int) -> Range<Int> {
      let (from, to) =
        wholeOnly
        ? ((low * scale - 0.001).rounded(.up), (high * scale + 0.001).rounded(.down))
        : ((low * scale).rounded(.down), (high * scale).rounded(.up))
      let first = Int(min(max(from, 0), CGFloat(limit)))
      return first..<max(first, Int(min(max(to, 0), CGFloat(limit))))
    }
    return (range(area.minX, area.maxX, width), range(area.minY, area.maxY, height))
  }

  /// The brightest value of red, green or blue anywhere in `area`, or nil if it holds no whole
  /// pixel.
  func brightest(in area: CGRect) -> Int? {
    let (columns, rows) = span(area, wholeOnly: true)
    guard !columns.isEmpty, !rows.isEmpty else { return nil }
    var most: UInt8 = 0
    for row in rows {
      let line = pixels + (height - 1 - row) * context.bytesPerRow
      for column in columns {
        let pixel = line + column * 4
        most = max(most, pixel[0], pixel[1], pixel[2])
      }
    }
    return Int(most)
  }

  /// The widest part of `area` where nothing can be seen from its bottom to its top, in points.
  func widestGap(in area: CGRect) -> CGFloat {
    let (columns, rows) = span(area, wholeOnly: false)
    var (gap, widest) = (0, 0)
    for column in columns {
      gap = isBlank(column..<column + 1, rows) ? gap + 1 : 0
      widest = max(widest, gap)
    }
    return CGFloat(widest) / scale
  }

  /// Whether `area` is one flat colour, so that nobody sees anything in it.
  func isBlank(in area: CGRect) -> Bool {
    let (columns, rows) = span(area, wholeOnly: false)
    return isBlank(columns, rows)
  }

  private func isBlank(_ columns: Range<Int>, _ rows: Range<Int>) -> Bool {
    guard let column = columns.first, let row = rows.first else { return true }
    var (low, high) = (colour(column, row), colour(column, row))
    for row in rows {
      for column in columns {
        let here = colour(column, row)
        low = (min(low.red, here.red), min(low.green, here.green), min(low.blue, here.blue))
        high = (max(high.red, here.red), max(high.green, here.green), max(high.blue, here.blue))
        if high.red - low.red > 24 || high.green - low.green > 24 || high.blue - low.blue > 24 {
          return false
        }
      }
    }
    return true
  }

  /// How much of `area`, in square points, looks clearly different in `other`, which shows the
  /// part of the same page that begins at `corner`.
  func difference(from other: Rendering, at corner: CGPoint) -> CGFloat {
    var count = 0
    compare(with: other, at: corner) { here, there in
      if Self.differs(here, there, by: 90) { count += 1 }
    }
    return CGFloat(count) / (scale * scale)
  }

  /// What part of the ink in `mark` is here too, or nil if there is too little to tell.
  func share(ofInkIn mark: Rendering, at corner: CGPoint, except hidden: [CGRect]) -> Double? {
    // Dark pixels can be told from paper even with something drawn over them. Very thin lines have
    // none, so for those it looks for paler ones, and more closely.
    share(ofInkIn: mark, at: corner, except: hidden, darkerThan: 400, within: 110)
      ?? share(ofInkIn: mark, at: corner, except: hidden, darkerThan: 615, within: 45)
  }

  private func share(
    ofInkIn mark: Rendering, at corner: CGPoint, except hidden: [CGRect], darkerThan least: Int,
    within tolerance: Int
  ) -> Double? {
    var (ink, found) = (0, 0)
    let (firstColumn, firstRow) = pixel(corner)
    let covered = hidden.map { span($0.insetBy(dx: -1, dy: -1), wholeOnly: false) }
    for row in 0..<mark.height where (0..<height).contains(row + firstRow) {
      for column in 0..<mark.width where (0..<width).contains(column + firstColumn) {
        let wanted = mark.colour(column, row)
        guard wanted.red + wanted.green + wanted.blue < least else { continue }
        let (x, y) = (column + firstColumn, row + firstRow)
        if covered.contains(where: { $0.columns.contains(x) && $0.rows.contains(y) }) { continue }
        ink += 1
        if !Self.differs(colour(x, y), wanted, by: tolerance) { found += 1 }
      }
    }
    return ink >= 12 ? Double(found) / Double(ink) : nil
  }

  private func pixel(_ point: CGPoint) -> (Int, Int) {
    (Int((point.x * scale).rounded()), Int((point.y * scale).rounded()))
  }

  private func compare(
    with other: Rendering, at corner: CGPoint, _ work: (Colour, Colour) -> Void
  ) {
    let (firstColumn, firstRow) = pixel(corner)
    for row in 0..<other.height where (0..<height).contains(row + firstRow) {
      for column in 0..<other.width where (0..<width).contains(column + firstColumn) {
        work(colour(column + firstColumn, row + firstRow), other.colour(column, row))
      }
    }
  }

  private static func differs(_ a: Colour, _ b: Colour, by least: Int) -> Bool {
    abs(a.red - b.red) > least || abs(a.green - b.green) > least || abs(a.blue - b.blue) > least
  }

  /// How dark each part of the page is, in squares with sides of `side` points, from 0 for white
  /// to 255. It says what the page looks like from across the room.
  func darkness(side: CGFloat) -> [Double] {
    let columns = max(Int((size.width / side).rounded(.up)), 1)
    let rows = max(Int((size.height / side).rounded(.up)), 1)
    var sums = [Int](repeating: 0, count: columns * rows)
    var counts = sums
    let places = (0..<width).map { min(Int(CGFloat($0) / scale / side), columns - 1) }
    for row in 0..<height {
      let line = pixels + (height - 1 - row) * context.bytesPerRow
      let start = min(Int(CGFloat(row) / scale / side), rows - 1) * columns
      for column in 0..<width {
        let pixel = line + column * 4
        sums[start + places[column]] += 765 - Int(pixel[0]) - Int(pixel[1]) - Int(pixel[2])
        counts[start + places[column]] += 3
      }
    }
    return zip(sums, counts).map { $1 == 0 ? 0 : Double($0) / Double($1) }
  }
}
