import CoreGraphics
import Foundation

/// One place the pen was, and how wide the ink is there. Measured from the top left of the pad, in points.
public struct InkPoint: Hashable, Sendable, Codable {
  public var x: Double
  public var y: Double
  public var width: Double

  public init(x: Double, y: Double, width: Double) {
    self.x = x
    self.y = y
    self.width = width
  }

  var location: CGPoint { CGPoint(x: x, y: y) }
}

/// One line, from when the pen touched down to when it was lifted.
public struct InkStroke: Hashable, Sendable, Codable {
  public var points: [InkPoint]

  public init(points: [InkPoint]) {
    self.points = points
  }
}

/// Turns what a finger or pen does into ink. It takes out the tremble, and makes slow parts wide and quick parts thin.
public struct InkPen: Sendable {
  public struct Nib: Equatable, Sendable {
    /// Widths in points at the size of the pad.
    public var thin = 1.15
    public var thick = 4.2
    /// Points a second. Slower than `slow` is as wide as it gets, quicker than `quick` as thin.
    public var slow = 90.0
    public var quick = 1150.0

    public init() {}
  }

  public private(set) var points: [InkPoint] = []

  private let nib: Nib
  private var x = SteadyValue()
  private var y = SteadyValue()
  private var lastRaw: CGPoint?
  private var lastTime = 0.0
  private var speed = 0.0

  public init(nib: Nib = Nib()) {
    self.nib = nib
  }

  /// - Parameters:
  ///   - time: In seconds, from any start.
  ///   - pressure: From 0 to 1, from a pen that feels it. Nil uses the speed instead.
  public mutating func add(_ location: CGPoint, time: Double, pressure: Double? = nil) {
    guard let lastRaw else {
      self.lastRaw = location
      lastTime = time
      _ = x.steadied(location.x, seconds: 0, speed: 0)
      _ = y.steadied(location.y, seconds: 0, speed: 0)
      points = [InkPoint(x: location.x, y: location.y, width: width(pressure: pressure) * 0.6)]
      return
    }
    // Two reports with the same time would make the speed endless.
    let seconds = max(time - lastTime, 0.001)
    let raw = hypot(location.x - lastRaw.x, location.y - lastRaw.y) / seconds
    speed += (raw - speed) * (1 - exp(-seconds / 0.03))
    self.lastRaw = location
    lastTime = time

    let next = CGPoint(
      x: x.steadied(location.x, seconds: seconds, speed: speed),
      y: y.steadied(location.y, seconds: seconds, speed: speed))
    append(next, width: width(pressure: pressure))
  }

  /// Lifts the pen. The line ends exactly where the finger did.
  public mutating func finish() -> InkStroke {
    guard let lastRaw, let first = points.first else { return InkStroke(points: []) }
    let last = points.last ?? first
    if hypot(lastRaw.x - last.x, lastRaw.y - last.y) > 0.4 {
      append(lastRaw, width: last.width)
    }
    if length < 2 {
      // A dot, as over an i.
      return InkStroke(points: [InkPoint(x: last.x, y: last.y, width: nib.thick * 1.05)])
    }
    taper()
    return InkStroke(points: Self.settled(points))
  }

  /// Takes out the last unevenness once the whole line is known. Each round first draws every point towards its
  /// neighbours and then pushes it back a little more, so loops keep their size. Points lie close together where the
  /// finger was slow, so sharp turns stay sharp.
  static func settled(_ points: [InkPoint], rounds: Int = 4) -> [InkPoint] {
    guard points.count > 4 else { return points }
    var points = points
    for share in (0..<rounds).flatMap({ _ in [0.5, -0.52] }) {
      let before = points
      for index in 1..<(points.count - 1) {
        let middleX = (before[index - 1].x + before[index + 1].x) / 2
        let middleY = (before[index - 1].y + before[index + 1].y) / 2
        points[index].x += share * (middleX - before[index].x)
        points[index].y += share * (middleY - before[index].y)
      }
    }
    return points
  }

  /// The line so far, up to where the finger is now. It is smoothed the way the finished line will be, so nothing
  /// moves when the finger is lifted.
  public var preview: InkStroke {
    guard let lastRaw, let last = points.last else { return InkStroke(points: []) }
    guard hypot(lastRaw.x - last.x, lastRaw.y - last.y) > 0.4 else { return InkStroke(points: Self.settled(points)) }
    let tip = InkPoint(x: lastRaw.x, y: lastRaw.y, width: last.width)
    return InkStroke(points: Self.settled(points + [tip]))
  }

  private var length: Double {
    zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
  }

  private func width(pressure: Double?) -> Double {
    if let pressure {
      return nib.thin + (nib.thick - nib.thin) * pow(min(max(pressure, 0), 1), 0.7)
    }
    let t = min(max((speed - nib.slow) / (nib.quick - nib.slow), 0), 1)
    // Falls quickly at first, the way ink does when a pen begins to move.
    return nib.thick + (nib.thin - nib.thick) * pow(t, 0.62)
  }

  private mutating func append(_ location: CGPoint, width: Double) {
    guard let last = points.last else { return }
    let distance = hypot(location.x - last.x, location.y - last.y)
    guard distance > 0.4 else { return }
    // Ink can't change its width at once, whatever the speed does.
    let change = min(max(width - last.width, -0.14 * distance), 0.14 * distance)
    points.append(InkPoint(x: location.x, y: location.y, width: last.width + change))
  }

  /// A line drawn in one go leaves the paper thin.
  private mutating func taper() {
    guard speed > nib.slow * 2 else { return }
    var distance = 0.0
    for index in points.indices.reversed() {
      let share = min(distance / 12, 1)
      points[index].width = max(points[index].width * (0.3 + 0.7 * share), nib.thin * 0.4)
      if share >= 1 { break }
      if index > 0 {
        distance += hypot(points[index].x - points[index - 1].x, points[index].y - points[index - 1].y)
      }
    }
  }
}

/// The one euro filter: steady when slow, when a tremble shows, and quick when quick, when a delay would.
struct SteadyValue: Sendable {
  private static let stillCutoff = 5.0
  private static let quickening = 0.035

  private var value: Double?

  mutating func steadied(_ next: Double, seconds: Double, speed: Double) -> Double {
    guard let value, seconds > 0 else {
      self.value = next
      return next
    }
    let cutoff = Self.stillCutoff + Self.quickening * speed
    let share = 1 / (1 + 1 / (2 * .pi * cutoff * seconds))
    let steadied = value + (next - value) * share
    self.value = steadied
    return steadied
  }
}

/// Draws ink.
public enum Ink {
  /// The outline of the strokes, to be filled. The same shape goes on the pad, in the list and on the page.
  ///
  /// Places where lines cross are merged. Left as they are, their edges would be drawn rough. That takes some
  /// milliseconds for a name, and more for a scribble, so it can be called from any thread.
  public static func outline(_ strokes: [InkStroke]) -> CGPath {
    let path = CGMutablePath()
    for stroke in strokes { add(stroke.points, from: 0, to: stroke.points.count - 1, to: path) }
    return path.normalized(using: .winding)
  }

  /// A short part of one line, ready at once. The line still being drawn is put together from these.
  static func part(of points: [InkPoint], from start: Int, to end: Int) -> CGPath {
    let path = CGMutablePath()
    add(points, from: start, to: end, to: path)
    return path
  }

  private static func add(_ points: [InkPoint], from first: Int, to last: Int, to path: CGMutablePath) {
    guard points.indices.contains(first), points.indices.contains(last) else { return }
    guard first < last else {
      let dot = points[first]
      let radius = dot.width / 2
      path.addEllipse(in: CGRect(x: dot.x - radius, y: dot.y - radius, width: dot.width, height: dot.width))
      return
    }
    let curve = even(smoothed(points, from: first, to: last))
    var start = 0
    for index in 1..<curve.count where index == curve.count - 1 || turnsSharply(curve, at: index) {
      addRibbon(curve[start...index], to: path)
      start = index
    }
  }

  /// True where the line turns in less room than its own width. The inner edge would cross itself there, so one ribbon
  /// ends and the next begins, and their round ends make the corner.
  private static func turnsSharply(_ curve: [InkPoint], at index: Int) -> Bool {
    let before = curve[index - 1]
    let here = curve[index]
    let after = curve[index + 1]
    let into = atan2(here.y - before.y, here.x - before.x)
    let out = atan2(after.y - here.y, after.x - here.x)
    let turn = abs(remainder(out - into, 2 * .pi))
    let length = (hypot(here.x - before.x, here.y - before.y) + hypot(after.x - here.x, after.y - here.y)) / 2
    return length < turn * here.width * 0.6
  }

  /// Both edges of the line as one shape, with a round end on each side.
  private static func addRibbon(_ curve: ArraySlice<InkPoint>, to path: CGMutablePath) {
    guard curve.count > 1, let first = curve.first, let last = curve.last else { return }
    var left: [CGPoint] = []
    var right: [CGPoint] = []
    var startAngle = 0.0
    var endAngle = 0.0
    for index in curve.indices {
      let before = curve[max(index - 1, curve.startIndex)]
      let after = curve[min(index + 1, curve.endIndex - 1)]
      let angle = atan2(after.y - before.y, after.x - before.x)
      if index == curve.startIndex { startAngle = angle }
      endAngle = angle
      let point = curve[index]
      let across = CGVector(dx: -sin(angle) * point.width / 2, dy: cos(angle) * point.width / 2)
      left.append(CGPoint(x: point.x + across.dx, y: point.y + across.dy))
      right.append(CGPoint(x: point.x - across.dx, y: point.y - across.dy))
    }
    path.move(to: right[0])
    addCurve(through: right, to: path)
    path.addArc(
      center: last.location, radius: last.width / 2, startAngle: endAngle - .pi / 2, endAngle: endAngle + .pi / 2,
      clockwise: false)
    addCurve(through: left.reversed(), to: path)
    path.addArc(
      center: first.location, radius: first.width / 2, startAngle: startAngle + .pi / 2,
      endAngle: startAngle + 3 * .pi / 2, clockwise: false)
    path.closeSubpath()
  }

  /// Rounds the corners between points that already lie close together.
  private static func addCurve(through points: [CGPoint], to path: CGMutablePath) {
    for index in points.indices.dropFirst().dropLast() {
      let here = points[index]
      let next = points[index + 1]
      let isLast = index == points.count - 2
      path.addQuadCurve(
        to: isLast ? next : CGPoint(x: (here.x + next.x) / 2, y: (here.y + next.y) / 2), control: here)
    }
    if points.count == 2 { path.addLine(to: points[1]) }
  }

  /// Puts points on a curve through the given ones, close enough together that no corner can be seen.
  public static func smoothed(_ points: [InkPoint], step: Double = 1.6) -> [InkPoint] {
    points.count > 1 ? smoothed(points, from: 0, to: points.count - 1, step: step) : points
  }

  private static func smoothed(_ points: [InkPoint], from first: Int, to last: Int, step: Double = 1.6) -> [InkPoint] {
    var result = [points[first]]
    for index in first..<last {
      let start = points[index]
      let end = points[index + 1]
      // The ends have no neighbour, so the line goes on straight there.
      let before = index > 0 ? points[index - 1] : mirrored(end, about: start)
      let after = index + 2 < points.count ? points[index + 2] : mirrored(start, about: end)
      let count = max(1, Int((hypot(end.x - start.x, end.y - start.y) / step).rounded(.up)))
      for piece in 1...count {
        let t = Double(piece) / Double(count)
        let location = catmullRom(before, start, end, after, t)
        let eased = t * t * (3 - 2 * t)
        result.append(
          InkPoint(x: location.x, y: location.y, width: start.width + (end.width - start.width) * eased))
      }
    }
    return result
  }

  /// The same curve with all points equally far apart. A finger that nearly stands still reports places so close
  /// together that their directions mean nothing.
  static func even(_ curve: [InkPoint], step: Double = 1.4) -> [InkPoint] {
    guard let first = curve.first, let last = curve.last, curve.count > 2 else { return curve }
    var result = [first]
    var wait = step
    for (start, end) in zip(curve, curve.dropFirst()) {
      let distance = hypot(end.x - start.x, end.y - start.y)
      guard distance > 0 else { continue }
      var place = wait
      while place < distance {
        let t = place / distance
        result.append(
          InkPoint(
            x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t,
            width: start.width + (end.width - start.width) * t))
        place += step
      }
      wait = place - distance
    }
    // The last step is whatever is left. One that is far too short is joined with the step before it.
    if result.count > 1, let end = result.last, hypot(last.x - end.x, last.y - end.y) < step / 2 { result.removeLast() }
    result.append(last)
    return result
  }

  private static func mirrored(_ point: InkPoint, about centre: InkPoint) -> InkPoint {
    InkPoint(x: 2 * centre.x - point.x, y: 2 * centre.y - point.y, width: centre.width)
  }

  /// Centripetal, the kind that never makes loops of its own between points that lie unevenly.
  private static func catmullRom(
    _ a: InkPoint, _ b: InkPoint, _ c: InkPoint, _ d: InkPoint, _ t: Double
  ) -> CGPoint {
    func knot(_ from: InkPoint, _ to: InkPoint) -> Double {
      max(pow(hypot(to.x - from.x, to.y - from.y), 0.5), 0.0001)
    }
    let t0 = 0.0
    let t1 = t0 + knot(a, b)
    let t2 = t1 + knot(b, c)
    let t3 = t2 + knot(c, d)
    let time = t1 + (t2 - t1) * t
    func mix(_ p: CGPoint, _ q: CGPoint, _ from: Double, _ to: Double) -> CGPoint {
      let share = (time - from) / (to - from)
      return CGPoint(x: p.x + (q.x - p.x) * share, y: p.y + (q.y - p.y) * share)
    }
    let a1 = mix(a.location, b.location, t0, t1)
    let a2 = mix(b.location, c.location, t1, t2)
    let a3 = mix(c.location, d.location, t2, t3)
    return mix(mix(a1, a2, t0, t2), mix(a2, a3, t1, t3), t1, t2)
  }
}

/// Where on the pad a finger on the trackpad is.
///
/// The trackpad is exactly as wide as the line to sign on. Each place on it is always the same place on the pad, so a
/// lifted finger can come back for the dot on an i.
public struct TrackpadMap: Equatable, Sendable {
  public var pad: CGSize
  /// The space left and right of the line.
  public var inset: CGFloat

  public init(pad: CGSize, inset: CGFloat) {
    self.pad = pad
    self.inset = inset
  }

  /// - Parameters:
  ///   - position: From 0 to 1, with the origin at the trackpad's lower left, as a touch reports it.
  ///   - device: The trackpad's size. Both directions keep the same scale, so round stays round.
  public func location(of position: CGPoint, device: CGSize) -> CGPoint {
    guard device.width > 0, device.height > 0 else { return CGPoint(x: pad.width / 2, y: pad.height / 2) }
    let width = pad.width - 2 * inset
    let height = width * device.height / device.width
    return CGPoint(x: inset + position.x * width, y: pad.height / 2 + (0.5 - position.y) * height)
  }
}
