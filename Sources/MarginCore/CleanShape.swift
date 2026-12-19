import CoreGraphics

/// What a rough stroke was meant to be, if that is clear.
///
/// It only looks at the points, so the same stroke always gives the same answer. Turning writing
/// into a circle by mistake is worse than leaving a circle rough, so anything doubtful is left
/// alone.
public enum CleanShape: Equatable, Sendable {
  case line(from: CGPoint, to: CGPoint)
  case arrow(from: CGPoint, to: CGPoint)
  case box(CGRect)
  case circle(CGRect)

  /// Shorter strokes are dots and bits of letters.
  private static let leastLength: CGFloat = 15

  public init?(_ rough: [CGPoint]) {
    var points: [CGPoint] = []
    for point in rough.prefix(Limits.pointsPerMark) where point.x.isFinite && point.y.isFinite {
      if points.last.map({ $0.distance(to: point) >= 0.5 }) ?? true { points.append(point) }
    }
    let size = points.bounds.size
    guard points.count > 1, hypot(size.width, size.height) >= Self.leastLength else { return nil }
    points = Self.evenlySpaced(points)
    guard
      let shape = Self.line(points) ?? Self.arrow(points) ?? Self.closed(points)
    else { return nil }
    self = shape
  }

  /// The clean shape in place of `mark`: the same mark, in the same ink and width.
  public func mark(insteadOf mark: Mark) -> Mark {
    var clean = mark
    clean.kind =
      switch self {
      case .line(let a, let b): .line(from: a, to: b)
      case .arrow(let a, let b): .arrow(from: a, to: b)
      case .box(let rect): .box(rect)
      case .circle(let rect): .circle(rect)
      }
    return clean
  }

  /// The same line with as many points on each part of it, however fast that was drawn.
  private static func evenlySpaced(_ points: [CGPoint], count: Int = 128) -> [CGPoint] {
    let total = length(of: points)
    guard total > 0 else { return points }
    let step = total / CGFloat(count - 1)
    var result = [points[0]]
    var walked: CGFloat = 0
    for (a, b) in zip(points, points.dropFirst()) {
      let piece = a.distance(to: b)
      while piece > 0, walked + piece >= step * CGFloat(result.count), result.count < count - 1 {
        result.append(a + (b - a) * ((step * CGFloat(result.count) - walked) / piece))
      }
      walked += piece
    }
    return result + [points[points.count - 1]]
  }

  private static func length(of points: [CGPoint]) -> CGFloat {
    zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
  }

  // MARK: Lines and arrows

  private static func isStraight(_ points: some Collection<CGPoint>, bow: CGFloat) -> Bool {
    let points = Array(points)
    guard points.count > 1 else { return false }
    let (start, end) = (points[0], points[points.count - 1])
    let reach = start.distance(to: end)
    return length(of: points) <= reach * 1.08
      && points.allSatisfy { $0.distance(toSegment: start, end) <= max(reach * bow, 1) }
  }

  private static func line(_ points: [CGPoint]) -> CleanShape? {
    guard isStraight(points, bow: 0.04) else { return nil }
    let (start, end) = level(points[0], points[points.count - 1])
    return .line(from: start, to: end)
  }

  /// Nobody means a line to be off by two degrees.
  private static func level(_ a: CGPoint, _ b: CGPoint) -> (CGPoint, CGPoint) {
    let (across, up) = (abs(a.x - b.x), abs(a.y - b.y))
    if up < across * 0.045 {
      let y = (a.y + b.y) / 2
      return (CGPoint(x: a.x, y: y), CGPoint(x: b.x, y: y))
    }
    if across < up * 0.045 {
      let x = (a.x + b.x) / 2
      return (CGPoint(x: x, y: a.y), CGPoint(x: x, y: b.y))
    }
    return (a, b)
  }

  /// A straight line, and then without lifting the pen a short line back on each side of its end.
  private static func arrow(_ points: [CGPoint]) -> CleanShape? {
    let start = points[0]
    let distances = points.map(start.distance(to:))
    // The pen comes by the tip twice, and the second time can be a hair further out.
    guard let farthest = distances.max(),
      var turn = distances.firstIndex(where: { $0 >= farthest * 0.97 })
    else { return nil }
    while turn + 1 < points.count, distances[turn + 1] > distances[turn] { turn += 1 }
    guard isStraight(points[...turn], bow: 0.06) else { return nil }
    let tip = points[turn]
    let reach = start.distance(to: tip)
    guard reach >= leastLength else { return nil }
    let ahead = (tip - start) * (1 / reach)
    // Where the rest goes, seen from the tip: along the line, and off to its left.
    let head = points[turn...].map { point in
      let away = point - tip
      return (
        along: away.x * ahead.x + away.y * ahead.y, aside: ahead.x * away.y - ahead.y * away.x
      )
    }
    guard let left = head.indices.max(by: { head[$0].aside < head[$1].aside }),
      let right = head.indices.min(by: { head[$0].aside < head[$1].aside })
    else { return nil }
    let least = max(reach * 0.06, 2)
    guard
      [head[left], head[right]].allSatisfy({
        (least...max(reach * 0.5, least)).contains(abs($0.aside)) && $0.along < -reach * 0.03
      }), head[left].aside > 0, head[right].aside < 0,
      head.allSatisfy({ (-reach * 0.6...reach * 0.08).contains($0.along) }),
      // Between the two it comes by the tip again. Otherwise it is a hook or a loop.
      head[min(left, right)...max(left, right)].contains(where: {
        hypot($0.along, $0.aside) <= max(reach * 0.1, 3)
      })
    else { return nil }
    let (from, to) = level(start, tip)
    return .arrow(from: from, to: to)
  }

  // MARK: Boxes and circles

  private static func closed(_ points: [CGPoint]) -> CleanShape? {
    let size = points.bounds.size
    let diagonal = hypot(size.width, size.height)
    // Most people draw a little past where they began, and that piece isn't part of the shape.
    let lastPart = points.indices.suffix(points.count / 4)
    guard
      let end = lastPart.min(by: {
        points[0].distance(to: points[$0]) < points[0].distance(to: points[$1])
      }), points[0].distance(to: points[end]) <= diagonal * 0.18
    else { return nil }
    let loop = Array(points[...end])
    let area = loop.bounds
    let (short, long) = (min(area.width, area.height), max(area.width, area.height))
    guard short >= 8, short >= long * 0.08 else { return nil }

    // Stretched so that the area is 2 by 2 around (0, 0). A box is then a square, and a circle is
    // round, however long it was drawn.
    let stretched = evenlySpaced(
      loop.map {
        CGPoint(
          x: ($0.x - area.midX) / area.width * 2, y: ($0.y - area.midY) / area.height * 2)
      })
    guard goesRoundOnce(stretched) else { return nil }
    func error(_ distance: (CGPoint) -> CGFloat) -> CGFloat {
      let squares = stretched.reduce(0) { $0 + distance($1) * distance($1) }
      return (squares / CGFloat(stretched.count)).squareRoot()
    }
    // The rough line touches the edges of the area only here and there, so a little inside is right.
    let middle = stretched.reduce(0) { $0 + $1.length } / CGFloat(stretched.count)
    let fromCircle = error { $0.length - min(middle, 1) }
    let fromBox = error { max(abs($0.x), abs($0.y)) - 0.97 }
    let reachesCorners = [(-1, -1), (1, -1), (1, 1), (-1, 1)].allSatisfy { corner in
      stretched.contains { $0.distance(to: CGPoint(x: corner.0, y: corner.1)) < 0.27 }
    }
    if reachesCorners, fromBox < 0.08, fromBox < fromCircle * 0.8 {
      return .box(box(loop, stretched: area))
    }
    if !reachesCorners, fromCircle < 0.085, fromCircle < fromBox * 0.8 {
      return .circle(round(area, scale: min(middle, 1)))
    }
    return nil
  }

  private static func goesRoundOnce(_ points: [CGPoint]) -> Bool {
    var (turned, wandered): (CGFloat, CGFloat) = (0, 0)
    for (a, b) in zip(points, points.dropFirst()) {
      let angle = atan2(a.x * b.y - a.y * b.x, a.x * b.x + a.y * b.y)
      turned += angle
      wandered += abs(angle)
    }
    let turns = abs(turned) / (2 * .pi)
    return (0.85...1.15).contains(turns) && wandered < abs(turned) * 1.15
  }

  /// Each side goes where most of the line along it is, not where it strays furthest.
  private static func box(_ points: [CGPoint], stretched area: CGRect) -> CGRect {
    var sides: [[CGFloat]] = [[], [], [], []]
    for point in points {
      let x = (point.x - area.midX) / area.width
      let y = (point.y - area.midY) / area.height
      // Corners belong to two sides and would pull both off.
      if abs(abs(x) - abs(y)) < 0.08 { continue }
      if abs(x) > abs(y) {
        sides[x < 0 ? 0 : 1].append(point.x)
      } else {
        sides[y < 0 ? 2 : 3].append(point.y)
      }
    }
    func middle(_ values: [CGFloat], or edge: CGFloat) -> CGFloat {
      values.isEmpty ? edge : values.sorted()[values.count / 2]
    }
    let (left, right) = (middle(sides[0], or: area.minX), middle(sides[1], or: area.maxX))
    let (bottom, top) = (middle(sides[2], or: area.minY), middle(sides[3], or: area.maxY))
    return CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
  }

  private static func round(_ area: CGRect, scale: CGFloat) -> CGRect {
    var (width, height) = (area.width * scale, area.height * scale)
    // Nearly round was meant to be round.
    if abs(width - height) < max(width, height) * 0.12 {
      width = (width + height) / 2
      height = width
    }
    return CGRect(
      x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height)
  }
}
