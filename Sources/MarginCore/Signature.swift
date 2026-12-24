import CoreGraphics

/// A name written by hand, as lines that are thicker where the pen was slow or pressed.
///
/// It has no size of its own. `Mark.signature` puts it on a line.
public struct Signature: Equatable, Sendable, Codable {
  public struct Point: Equatable, Sendable, Codable {
    public var x: CGFloat
    public var y: CGFloat
    /// How thick the line is here.
    public var width: CGFloat

    public init(x: CGFloat, y: CGFloat, width: CGFloat) {
      self.x = x
      self.y = y
      self.width = width
    }

    var place: CGPoint { CGPoint(x: x, y: y) }
  }

  /// Measured so that everything, with the thickness of the lines, lies between (0, 0) and `size`,
  /// and the longer side of `size` is 1.
  public let strokes: [[Point]]
  public let size: CGSize
  /// How high the line to sign on runs through it. Letters like g and y hang below.
  public let baseline: CGFloat

  /// `strokes` in any measure, such as points on the signature pad, and `baseline` in the same.
  /// Returns nil if nothing can be seen. Without a baseline the lowest point stands on the line.
  public init?(_ strokes: [[Point]], baseline: CGFloat? = nil) {
    let drawn = strokes.map(Self.settled).filter { !$0.isEmpty }
    let box = drawn.joined().reduce(CGRect.null) { box, point in
      box.union(
        CGRect(origin: point.place, size: .zero).insetBy(dx: -point.width / 2, dy: -point.width / 2)
      )
    }
    let side = max(box.width, box.height)
    guard !box.isNull, side.isFinite, side > 0, [box.minX, box.minY].allSatisfy(\.isFinite),
      baseline?.isFinite ?? true
    else { return nil }
    self.strokes = drawn.map { stroke in
      stroke.map {
        Point(x: ($0.x - box.minX) / side, y: ($0.y - box.minY) / side, width: $0.width / side)
      }
    }
    size = CGSize(width: box.width / side, height: box.height / side)
    self.baseline = baseline.map { min(max(($0 - box.minY) / side, 0), box.height / side) } ?? 0
    guard isUsable else { return nil }
  }

  /// Whether it is the same one, also after it was written down and read again.
  public func isSame(as other: Signature) -> Bool {
    guard strokes.map(\.count) == other.strokes.map(\.count) else { return false }
    return zip(strokes.joined(), other.strokes.joined()).allSatisfy { point, another in
      point.place.distance(to: another.place) < 0.001
    }
  }

  var isUsable: Bool {
    let points = strokes.reduce(0) { $0 + $1.count }
    return (1...Limits.pointsPerMark).contains(points) && strokes.allSatisfy { !$0.isEmpty }
      && strokes.joined().allSatisfy {
        (-0.01...1.01).contains($0.x) && (-0.01...1.01).contains($0.y) && $0.width > 0
          && $0.width <= 1.01
      }
      && (0.0001...1).contains(size.width) && (0.0001...1).contains(size.height)
      && (0...1).contains(baseline)
  }

  /// Evens out the thickness and drops what can't be drawn.
  private static func settled(_ raw: [Point]) -> [Point] {
    var points: [Point] = []
    for point in raw where point.x.isFinite && point.y.isFinite && point.width.isFinite {
      let point = Point(x: point.x, y: point.y, width: max(point.width, 0.01))
      if let last = points.last, last.place == point.place { continue }
      points.append(point)
    }
    guard points.count > 2 else { return points }
    let widths = points.map(\.width)
    for index in 1..<points.count - 1 {
      points[index].width = (widths[index - 1] + 2 * widths[index] + widths[index + 1]) / 4
    }
    return points
  }

  /// The ink as one shape to fill, with a longer side of 1.
  var outline: CGPath {
    let path = CGMutablePath()
    for stroke in strokes {
      // Corners and ends are round because a circle sits on each point, and the pieces between
      // them run along the sides of the two circles.
      let points = Self.filledIn(stroke)
      for point in points {
        path.addEllipse(
          in: CGRect(origin: point.place, size: .zero)
            .insetBy(dx: -point.width / 2, dy: -point.width / 2))
      }
      for (a, b) in zip(points, points.dropFirst()) {
        let along = b.place - a.place
        guard along.length > 0 else { continue }
        // Always the same way round, or overlapping pieces would cancel each other out.
        let side = CGPoint(x: -along.y, y: along.x) * (0.5 / along.length)
        path.move(to: a.place - side * a.width)
        path.addLine(to: b.place - side * b.width)
        path.addLine(to: b.place + side * b.width)
        path.addLine(to: a.place + side * a.width)
        path.closeSubpath()
      }
    }
    return path
  }

  /// Adds points on the curve through the given ones, so that bends are round at any size.
  private static func filledIn(_ stroke: [Point]) -> [Point] {
    guard stroke.count > 2 else { return stroke }
    var points = [stroke[0]]
    for index in stroke.indices.dropLast() {
      let (start, end) = (stroke[index], stroke[index + 1])
      let before = index > 0 ? stroke[index - 1] : start
      let after = index + 2 < stroke.count ? stroke[index + 2] : end
      let (one, two) = Stroke.controls(before.place, start.place, end.place, after.place)
      let steps = min(max(Int(start.place.distance(to: end.place) / 0.008), 1), 8)
      for step in 1...steps {
        let t = CGFloat(step) / CGFloat(steps)
        let s = 1 - t
        let place =
          start.place * (s * s * s) + one * (3 * s * s * t) + two * (3 * s * t * t)
          + end.place * (t * t * t)
        points.append(
          Point(x: place.x, y: place.y, width: start.width * s + end.width * t))
      }
    }
    return points
  }
}

/// A signature on a page.
public struct PlacedSignature: Equatable, Sendable, Codable {
  public let signature: Signature
  /// On the page as it is seen. It keeps the proportions of the signature.
  public internal(set) var frame: CGRect
  /// Which way it lies, if the page was turned under it.
  public internal(set) var turn = QuarterTurn.none

  /// How far the line it stands on is from the lower edge of an area, such as a blank with a printed
  /// line under it.
  ///
  /// - Parameter turn: Which way the area lies, if the page was turned under it.
  public func distance(toFootOf area: CGRect, lying turn: QuarterTurn) -> CGFloat {
    let own = frame.applying((-self.turn).aboutOrigin)
    let foot = own.minY + signature.baseline * own.width / signature.size.width
    let middle = CGPoint(x: own.midX, y: foot).applying(self.turn.aboutOrigin)
      .applying((-turn).aboutOrigin)
    let line = area.applying((-turn).aboutOrigin)
    return hypot(max(line.minX - middle.x, middle.x - line.maxX, 0), middle.y - line.minY)
  }
}

extension Mark {
  /// Writes `signature` on a line. `start` is where the line begins, or where the signature should,
  /// and the signature gets `height`, or less if it would be wider than `width`.
  public static func signature(
    _ signature: Signature, on start: CGPoint, height: CGFloat, width: CGFloat = .infinity
  ) -> Mark {
    let scale = min(height / signature.size.height, width / signature.size.width)
    let frame = CGRect(
      x: start.x, y: start.y - signature.baseline * scale,
      width: signature.size.width * scale, height: signature.size.height * scale)
    return Mark(.signature(PlacedSignature(signature: signature, frame: frame)))
  }
}
