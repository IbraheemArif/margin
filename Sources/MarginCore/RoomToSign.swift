import CoreGraphics
import Foundation

// Where a signature goes that somebody puts down beside no blank: on the rule under the pointer, as high as the room over
// it, and beside the print rather than over it.

/// Where a signature begins and how high it gets, for `Mark.signature`.
public struct RoomToSign: Equatable, Sendable {
  public var start: CGPoint
  public var height: CGFloat

  /// A name is as high as this at least, or nobody could read it, and at most.
  static let least: CGFloat = 18
  static let most: CGFloat = 40
  /// The widest that a name gets.
  static let widest: CGFloat = 180
}

extension Page {
  /// The room for a signature that somebody puts down at a point. The page is looked at as it is seen, with everything on
  /// it, so a scan and a page that was turned are like any other.
  public func roomToSign(_ name: Signature, at point: CGPoint) -> RoomToSign {
    let paper = CGRect(origin: .zero, size: size)
    // As it always was, if there is nothing to go by.
    let usual = RoomToSign(start: point, height: name.height(most: RoomToSign.most))
    guard paper.contains(point), let print = Printed(self, around: point) else { return usual }
    let room = Placing(name: name, print: print, paper: paper)
    if let rule = print.rule(under: point) {
      return room.best(at: point.x, on: rule.height, within: rule.span) ?? usual
    }
    return room.best(near: point) ?? RoomToSign(start: point, height: name.height(most: RoomToSign.least))
  }
}

extension Signature {
  /// The height it gets, so that it isn't wider than one is.
  fileprivate func height(most: CGFloat) -> CGFloat { min(most, RoomToSign.widest * size.height / size.width) }
}

/// Tries one place after another.
private struct Placing {
  let name: Signature
  let print: Printed
  let paper: CGRect

  /// All of the signature. What hangs under its line counts too.
  private func frame(_ start: CGPoint, _ height: CGFloat) -> CGRect {
    let scale = height / name.size.height
    return CGRect(
      x: start.x, y: start.y - name.baseline * scale, width: name.size.width * scale, height: height)
  }

  /// The heights to try, the largest first. A long name is lower than 18 anyway.
  private var heights: [CGFloat] {
    let (most, least) = (name.height(most: RoomToSign.most), name.height(most: RoomToSign.least))
    return Array(stride(from: most, to: least, by: -1)) + [least]
  }

  /// All of it lies on the paper, also at the edge.
  private func onPaper(_ start: CGPoint, _ height: CGFloat) -> CGPoint {
    let whole = frame(start, height)
    let x = min(max(whole.minX, paper.minX), max(paper.maxX - whole.width, paper.minX))
    let y = min(max(whole.minY, paper.minY), max(paper.maxY - whole.height, paper.minY))
    return CGPoint(x: start.x + x - whole.minX, y: start.y + y - whole.minY)
  }

  /// On a rule: where the pointer is, or else as near to it as nothing is printed.
  func best(at x: CGFloat, on height: CGFloat, within span: ClosedRange<CGFloat>) -> RoomToSign? {
    func start(_ x: CGFloat, _ high: CGFloat) -> CGPoint {
      let width = frame(.zero, high).width
      // A name that is longer than its rule begins where that does.
      return CGPoint(x: max(min(x, span.upperBound - width), span.lowerBound), y: height)
    }
    for hangs in [true, false] {
      // What is printed right under a rule is its name. Letters may hang into it if there is no other place.
      func isFree(_ place: CGPoint, _ high: CGFloat) -> Bool {
        let whole = frame(place, high)
        guard whole.minX >= paper.minX, whole.maxX <= paper.maxX else { return false }
        let over = CGRect(x: whole.minX, y: height, width: whole.width, height: whole.maxY - height)
        let under = CGRect(x: whole.minX, y: whole.minY, width: whole.width, height: height - whole.minY)
        return print.isFree(over, besides: height) && (!hangs || print.isFree(under, besides: height))
      }
      if let high = heights.first(where: { isFree(start(x, $0), $0) }) {
        return RoomToSign(start: start(x, high), height: high)
      }
      guard let least = heights.last else { continue }
      let width = frame(.zero, least).width
      let places = stride(from: span.lowerBound, through: max(span.lowerBound, span.upperBound - width), by: 2)
      if let near = places.filter({ isFree(CGPoint(x: $0, y: height), least) }).min(by: { abs($0 - x) < abs($1 - x) }) {
        let place = CGPoint(x: near, y: height)
        return RoomToSign(start: place, height: heights.first { isFree(place, $0) } ?? least)
      }
    }
    // Print all along it. It is as small as it can be and still be read.
    return heights.last.map { RoomToSign(start: start(x, $0), height: $0) }
  }

  /// Anywhere else: where the pointer is, or else as near to it as nothing is printed.
  func best(near point: CGPoint) -> RoomToSign? {
    func isFree(_ place: CGPoint, _ high: CGFloat) -> Bool {
      let whole = frame(place, high)
      return paper.insetBy(dx: -0.01, dy: -0.01).contains(whole) && print.isFree(whole)
    }
    if let high = heights.first(where: { isFree(onPaper(point, $0), $0) }) {
      return RoomToSign(start: onPaper(point, high), height: high)
    }
    guard let least = heights.last else { return nil }
    let (across, up) = (
      stride(from: CGFloat(-240), through: 240, by: 3), stride(from: CGFloat(-30), through: 30, by: 3)
    )
    let places = up.flatMap { y in across.map { x in CGPoint(x: x, y: y) } }
      .sorted { hypot($0.x, $0.y) < hypot($1.x, $1.y) }
    for step in places {
      let place = CGPoint(x: point.x + step.x, y: point.y + step.y)
      if isFree(place, least) {
        return RoomToSign(start: place, height: heights.first { isFree(place, $0) } ?? least)
      }
    }
    return nil
  }
}

/// Where something is printed in a strip of a page, from a small picture of it.
private struct Printed {
  struct Rule {
    /// Its upper edge.
    let height: CGFloat
    let span: ClosedRange<CGFloat>
  }

  private static let scale: CGFloat = 3
  /// Lighter than this, it is the paper of a scan or a pale ground.
  private static let faintest = 40
  /// As many dark points as a full stop has.
  private static let speck = 9
  /// How far from the pointer something can matter.
  private static let reach = CGSize(width: 430, height: 80)
  /// The shortest rule that somebody signs on.
  private static let shortest: CGFloat = 36
  /// How far a rule can be under the pointer, and how far over it.
  private static let farthest: (under: CGFloat, over: CGFloat) = (30, 14)

  private let area: CGRect
  private let (width, height): (Int, Int)
  /// How many dark points there are from the upper left corner to each point.
  private let sums: [Int32]

  init?(_ page: Page, around point: CGPoint) {
    let area = CGRect(origin: point, size: .zero).insetBy(dx: -Self.reach.width, dy: -Self.reach.height)
      .intersection(CGRect(origin: .zero, size: page.size)).integral
    let (width, height) = (Int(area.width * Self.scale), Int(area.height * Self.scale))
    guard width > 8, height > 8 else { return nil }
    var pixels = [UInt8](repeating: 255, count: width * height)
    let isDrawn = pixels.withUnsafeMutableBytes { memory -> Bool in
      guard
        let context = CGContext(
          data: memory.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return false }
      context.setFillColor(gray: 1, alpha: 1)
      context.fill(CGRect(x: 0, y: 0, width: width, height: height))
      context.scaleBy(x: Self.scale, y: Self.scale)
      context.translateBy(x: -area.minX, y: -area.minY)
      context.clip(to: area)
      return page.draw(in: context)
    }
    guard isDrawn else { return nil }
    var counts = [Int](repeating: 0, count: 256)
    for pixel in pixels { counts[Int(pixel)] += 1 }
    let paper = counts.indices.max { counts[$0] < counts[$1] } ?? 255
    var sums = [Int32](repeating: 0, count: (width + 1) * (height + 1))
    for row in 0..<height {
      var inRow: Int32 = 0
      for column in 0..<width {
        if abs(Int(pixels[row * width + column]) - paper) > Self.faintest { inRow += 1 }
        sums[(row + 1) * (width + 1) + column + 1] = sums[row * (width + 1) + column + 1] + inRow
      }
    }
    (self.area, self.width, self.height, self.sums) = (area, width, height, sums)
  }

  /// The dark points in some rows and columns.
  private func dark(_ rows: Range<Int>, _ columns: Range<Int>) -> Int {
    let (rows, columns) = (rows.clamped(to: 0..<height), columns.clamped(to: 0..<width))
    guard !rows.isEmpty, !columns.isEmpty else { return 0 }
    func sum(_ row: Int, _ column: Int) -> Int32 { sums[row * (width + 1) + column] }
    return Int(
      sum(rows.upperBound, columns.upperBound) - sum(rows.lowerBound, columns.upperBound)
        - sum(rows.upperBound, columns.lowerBound) + sum(rows.lowerBound, columns.lowerBound))
  }

  private func row(at y: CGFloat) -> Int { Int(((area.maxY - y) * Self.scale).rounded()) }
  private func column(at x: CGFloat) -> Int { Int(((x - area.minX) * Self.scale).rounded()) }

  /// Whether nothing is printed in a place. A speck on a scan is nothing.
  ///
  /// - Parameter rule: The rule that is signed on, which doesn't count.
  func isFree(_ place: CGRect, besides rule: CGFloat? = nil) -> Bool {
    guard place.width > 0, place.height > 0 else { return true }
    var rows = row(at: place.maxY)..<max(row(at: place.maxY), row(at: place.minY))
    let columns = column(at: place.minX)..<max(column(at: place.minX), column(at: place.maxX))
    if let rule {
      let (over, under) = (row(at: rule + 1), row(at: rule - 3.5))
      // It lies wholly over the rule or wholly under it.
      rows = place.midY > rule ? rows.clamped(to: 0..<max(over, 0)) : rows.clamped(to: min(under, height)..<height)
    }
    return dark(rows, columns) <= Self.speck
  }

  /// The rule that somebody who presses at a point means: the one they are right on, or the next one under it, or else
  /// one that they have just missed from below.
  func rule(under point: CGPoint) -> Rule? {
    let (middle, here) = (column(at: point.x), row(at: point.y))
    let (up, down) = (Int(Self.farthest.over * Self.scale), Int(Self.farthest.under * Self.scale))
    let on = Int(3 * Self.scale)
    for rows in [
      Array((here - on)...here).reversed(), Array(here...(here + down)), Array((here - up)...(here - on)).reversed(),
    ] {
      for row in rows where row >= 1 && row < height - 1 {
        guard let columns = ruled(row, at: middle) else { continue }
        // Up to its upper edge.
        var top = row
        while top > 0, dark(top - 1..<top, columns) * 10 >= columns.count * 2, row - top < 10 { top -= 1 }
        guard row - top < 9 else { continue }
        return Rule(
          height: area.maxY - CGFloat(top) / Self.scale,
          span: area.minX + CGFloat(columns.lowerBound) / Self.scale...area.minX + CGFloat(columns.upperBound)
            / Self.scale)
      }
    }
    return nil
  }

  /// From where to where a row of points is ruled, solid or with dots, if it is so at a column. The feet of a line of
  /// print aren't: there is print right over them.
  private func ruled(_ row: Int, at middle: Int) -> Range<Int>? {
    let gap = Int(3 * Self.scale)
    func isDark(_ column: Int) -> Bool { dark(row..<row + 1, column..<column + 1) > 0 }
    func end(_ step: Int) -> Int? {
      var (last, column, missing): (Int?, Int, Int) = (nil, middle, 0)
      while (0..<width).contains(column), missing <= gap {
        if isDark(column) { (last, missing) = (column, 0) } else { missing += 1 }
        column += step
      }
      return last
    }
    guard let left = end(-1), let right = end(1) else { return nil }
    let columns = min(left, right)..<max(left, right) + 1
    guard CGFloat(columns.count) >= Self.shortest * Self.scale else { return nil }
    let (own, over) = (dark(row..<row + 1, columns), dark(row - 6..<row - 3, columns))
    let isSolid = own * 10 >= columns.count * 9
    guard isSolid || own * 5 >= columns.count && over * 7 < columns.count * 3 else { return nil }
    // The edge of something wide and dark isn't one.
    return dark(row - 9..<row - 8, columns) * 2 < columns.count || dark(row + 8..<row + 9, columns) * 2 < columns.count
      ? columns : nil
  }
}
