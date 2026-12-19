import CoreGraphics

/// A line drawn by hand.
public struct Stroke: Equatable, Sendable, Codable {
  public let points: [CGPoint]

  /// Takes the points as they are.
  public init(_ points: [CGPoint]) { self.points = points }

  /// How far smoothing may take a line from where the hand was, in points. It is less than half the
  /// width of a pen line, so it takes the shake out of a line without moving it.
  public static let mostDrift: CGFloat = 1
  // What each step may use up of that. Together with the gap they stay below it.
  private static let gap: CGFloat = 0.15
  private static let leash: CGFloat = 0.5
  private static let slack: CGFloat = 0.12
  private static let bulge: CGFloat = 0.25

  /// Makes a line out of what the pointer reported. The ends stay where they are, and no part of
  /// the line ends up further than `mostDrift` from the hand.
  ///
  /// It is fast enough to be called again for each new point, so that a line doesn't change when
  /// the button is let go.
  public init(smoothing raw: [CGPoint]) {
    let heard = raw.filter { $0.x.isFinite && $0.y.isFinite }
    var kept: [CGPoint] = []
    for point in heard where kept.last.map({ $0.distance(to: point) >= Self.gap }) ?? true {
      kept.append(point)
    }
    if let last = heard.last, let end = kept.last, end != last {
      // The end has to be where the hand stopped, also when it stopped slowly.
      if kept.count > 1 { kept[kept.count - 1] = last } else { kept.append(last) }
    }
    points = Self.thinned(Self.settled(kept)).prefix(Limits.pointsPerMark).map(\.toHundredths)
  }

  /// Moves each point towards the middle of its neighbours, but never far from where it was.
  private static func settled(_ raw: [CGPoint]) -> [CGPoint] {
    guard raw.count > 2 else { return raw }
    // Slowly drawn lines have many points close together, and need more rounds for the same effect.
    let spacing =
      max(zip(raw, raw.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }, 0.01)
      / CGFloat(raw.count)
    var points = raw
    for _ in 0..<min(max(Int(8 / spacing), 2), 16) {
      var next = points
      for index in 1..<points.count - 1 {
        let (before, here, after) = (points[index - 1], points[index], points[index + 1])
        let aim = CGPoint(
          x: (before.x + 2 * here.x + after.x) / 4, y: (before.y + 2 * here.y + after.y) / 4)
        next[index] = aim.pulled(to: raw[index], within: leash)
      }
      points = next
    }
    return points
  }

  /// Leaves out points that the line would pass through anyway (Douglas and Peucker's method).
  private static func thinned(_ points: [CGPoint]) -> [CGPoint] {
    guard points.count > 2 else { return points }
    var isKept = [Bool](repeating: false, count: points.count)
    isKept[0] = true
    isKept[points.count - 1] = true
    var spans = [(0, points.count - 1)]
    while let (first, last) = spans.popLast() {
      var farthest = (distance: slack, index: -1)
      for index in first + 1..<max(last, first + 1) {
        let distance = points[index].distance(toSegment: points[first], points[last])
        if distance > farthest.distance { farthest = (distance, index) }
      }
      guard farthest.index > 0 else { continue }
      isKept[farthest.index] = true
      spans += [(first, farthest.index), (farthest.index, last)]
    }
    return zip(points, isKept).filter(\.1).map(\.0)
  }

  /// A curve through every point. It is the kind of Catmull-Rom curve that can't make loops or
  /// swing out past a sharp corner, because its speed follows the distance between the points.
  public var path: CGPath {
    let path = CGMutablePath()
    guard let first = points.first else { return path }
    path.move(to: first)
    for index in points.indices.dropLast() {
      let (start, end) = (points[index], points[index + 1])
      let before = index > 0 ? points[index - 1] : start
      let after = index + 2 < points.count ? points[index + 2] : end
      let (one, two) = Self.controls(before, start, end, after)
      // A smooth line needs far less than this. Only next to a sharp corner would the curve swing
      // out further, to where the hand never was.
      path.addCurve(
        to: end, control1: one.pulled(to: one.nearest(onSegment: start, end), within: Self.bulge),
        control2: two.pulled(to: two.nearest(onSegment: start, end), within: Self.bulge))
    }
    return path
  }

  static func controls(
    _ before: CGPoint, _ start: CGPoint, _ end: CGPoint, _ after: CGPoint
  ) -> (CGPoint, CGPoint) {
    let (a, b, c) = (
      before.distance(to: start), start.distance(to: end), end.distance(to: after)
    )
    let (ra, rb, rc) = (a.squareRoot(), b.squareRoot(), c.squareRoot())
    func control(
      _ near: CGPoint, _ far: CGPoint, _ outer: CGPoint, _ r: CGFloat, _ full: CGFloat
    ) -> CGPoint {
      // At either end of the line there is no outer point to steer by.
      guard full > 0, rb > 0 else { return near + (far - near) * (1 / 3) }
      let weight = 2 * full + 3 * r * rb + b
      let share = 3 * r * (r + rb)
      let sum = far * full - outer * b + near * weight
      return sum * (1 / share)
    }
    return (control(start, end, before, ra, a), control(end, start, after, rc, c))
  }
}

// MARK: - Arithmetic on points

extension CGPoint {
  static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
  static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
  static func * (a: CGPoint, factor: CGFloat) -> CGPoint {
    CGPoint(x: a.x * factor, y: a.y * factor)
  }

  var length: CGFloat { hypot(x, y) }
  func distance(to other: CGPoint) -> CGFloat { hypot(x - other.x, y - other.y) }

  func nearest(onSegment a: CGPoint, _ b: CGPoint) -> CGPoint {
    let along = b - a
    let square = along.x * along.x + along.y * along.y
    guard square > 0 else { return a }
    let share = ((x - a.x) * along.x + (y - a.y) * along.y) / square
    return a + along * min(max(share, 0), 1)
  }

  func distance(toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
    distance(to: nearest(onSegment: a, b))
  }

  func pulled(to anchor: CGPoint, within leash: CGFloat) -> CGPoint {
    let away = self - anchor
    let length = away.length
    return length <= leash ? self : anchor + away * (leash / length)
  }

  /// Nobody sees more than that, and saved work is a third of the size.
  var toHundredths: CGPoint {
    CGPoint(x: (x * 100).rounded() / 100, y: (y * 100).rounded() / 100)
  }
}

extension Collection where Element == CGPoint {
  /// The smallest rect around all of them, or null if there are none.
  var bounds: CGRect {
    reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
  }
}
