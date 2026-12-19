import CoreGraphics
import Foundation
import Testing

@testable import MarginCore

/// Lines drawn by hand: smooth, but where the hand was.
struct StrokeTests {
  /// An open curve with the shake of a hand and the uneven speed of a pointer.
  private func shaky(seed: UInt64, shake: CGFloat = 0.6) -> [CGPoint] {
    var random = SeededRandom(seed: seed)
    var t: CGFloat = 0
    var points: [CGPoint] = []
    while t < 6 {
      points.append(
        CGPoint(
          x: 100 + 60 * t + .random(in: -shake...shake, using: &random),
          y: 300 + 80 * sin(t * 2) + .random(in: -shake...shake, using: &random)))
      t += .random(in: 0.005...0.09, using: &random)
    }
    return points
  }

  private func along(_ path: CGPath) -> [CGPoint] {
    var points: [CGPoint] = []
    var last = CGPoint.zero
    path.applyWithBlock { element in
      let p = element.pointee.points
      switch element.pointee.type {
      case .moveToPoint:
        last = p[0]
        points.append(last)
      case .addCurveToPoint:
        for step in 1...20 {
          let (t, s) = (CGFloat(step) / 20, 1 - CGFloat(step) / 20)
          let a = last * (s * s * s) + p[0] * (3 * s * s * t)
          points.append(a + p[1] * (3 * s * t * t) + p[2] * (t * t * t))
        }
        last = p[2]
      default: Issue.record("Only curves are expected.")
      }
    }
    return points
  }

  private func distance(_ point: CGPoint, _ line: [CGPoint]) -> CGFloat {
    zip(line, line.dropFirst()).map { point.distance(toSegment: $0, $1) }.min() ?? .infinity
  }

  @Test(arguments: 1...12) func neverDriftsFromTheHand(_ seed: UInt64) throws {
    let hand = shaky(seed: seed)
    let stroke = Stroke(smoothing: hand)
    #expect(stroke.points.first == hand.first?.toHundredths)
    #expect(stroke.points.last == hand.last?.toHundredths)
    let drawn = along(stroke.path)
    #expect(drawn.allSatisfy { distance($0, hand) <= Stroke.mostDrift })
    #expect(hand.allSatisfy { distance($0, drawn) <= Stroke.mostDrift })
  }

  /// The place a curve is most tempted to swing out.
  @Test func doesNotCutOrOvershootACorner() {
    let hand =
      stride(from: 0, through: 100, by: 2).map { CGPoint(x: $0, y: 0) }
      + stride(from: 2, through: 100, by: 2).map { CGPoint(x: 100 - $0 * 0.2, y: $0) }
    let drawn = along(Stroke(smoothing: hand).path)
    #expect(drawn.allSatisfy { distance($0, hand) <= Stroke.mostDrift })
    #expect(distance(CGPoint(x: 100, y: 0), drawn) <= Stroke.mostDrift)
  }

  @Test func takesTheShakeOut() {
    func turning(_ points: [CGPoint]) -> CGFloat {
      var total: CGFloat = 0
      for index in points.indices.dropFirst().dropLast() {
        let (a, b) = (points[index] - points[index - 1], points[index + 1] - points[index])
        total += abs(atan2(a.x * b.y - a.y * b.x, a.x * b.x + a.y * b.y))
      }
      return total
    }
    let hand = shaky(seed: 3)
    #expect(turning(Stroke(smoothing: hand).points) < turning(hand) * 0.5)
  }

  @Test func keepsFewPointsOfAStraightLine() {
    let hand = (0...400).map { CGPoint(x: CGFloat($0), y: CGFloat($0) / 2) }
    #expect(Stroke(smoothing: hand).points.count == 2)
  }

  @Test func survivesPointsThatCannotBe() {
    let hand = [CGPoint(x: CGFloat.nan, y: 1), .zero, .zero, CGPoint(x: CGFloat.infinity, y: 0)]
    #expect(Stroke(smoothing: hand).points == [.zero])
    #expect(Stroke(smoothing: []).points.isEmpty)
    #expect(Stroke(smoothing: []).path.isEmpty)
  }
}

struct CleanShapeTests {
  /// Wobbles slowly, as a hand does, and shakes a little.
  private func rough(
    _ ideal: [CGPoint], seed: UInt64, wobble: CGFloat = 0.02, size: CGFloat = 100
  ) -> [CGPoint] {
    var random = SeededRandom(seed: seed)
    let phase = CGPoint(
      x: .random(in: 0...6, using: &random), y: .random(in: 0...6, using: &random))
    return ideal.enumerated().map { index, point in
      let t = CGFloat(index) / CGFloat(ideal.count) * 7
      return CGPoint(
        x: point.x + size * wobble * sin(t + phase.x) + .random(in: -0.4...0.4, using: &random),
        y: point.y + size * wobble * cos(t * 1.3 + phase.y)
          + .random(in: -0.4...0.4, using: &random))
    }
  }

  private func path(_ corners: [CGPoint], step: CGFloat = 3) -> [CGPoint] {
    var points = [corners[0]]
    for (a, b) in zip(corners, corners.dropFirst()) {
      let count = max(Int(a.distance(to: b) / step), 1)
      points += (1...count).map { a + (b - a) * (CGFloat($0) / CGFloat(count)) }
    }
    return points
  }

  private func arc(
    _ width: CGFloat, _ height: CGFloat, from: CGFloat, turns: CGFloat, inward: CGFloat = 0
  ) -> [CGPoint] {
    (0...90).map { step in
      let t = CGFloat(step) / 90
      let angle = from + t * turns * 2 * .pi
      let scale = 1 - inward * t
      return CGPoint(
        x: 200 + width / 2 * cos(angle) * scale, y: 300 + height / 2 * sin(angle) * scale)
    }
  }

  @Test(arguments: 1...30) func seesACircle(_ seed: UInt64) throws {
    var random = SeededRandom(seed: seed)
    let width = CGFloat.random(in: 40...200, using: &random)
    let height = seed % 3 == 0 ? width : .random(in: 25...160, using: &random)
    let direction: CGFloat = seed % 2 == 0 ? 1 : -1
    // Most people don't end where they began: some stop short, some go past it.
    let hand = rough(
      arc(
        width, height, from: .random(in: 0...6, using: &random),
        turns: direction * .random(in: 0.95...1.1, using: &random), inward: 0.03),
      seed: seed, size: min(width, height))
    guard case .circle(let rect) = CleanShape(hand) else {
      Issue.record(
        "A circle of \(width) by \(height) became \(String(describing: CleanShape(hand)))")
      return
    }
    let off = min(width, height) * 0.1 + 3
    #expect(abs(rect.midX - 200) < off && abs(rect.midY - 300) < off)
    #expect(abs(rect.width - width) < width * 0.14 && abs(rect.height - height) < height * 0.14)
  }

  @Test(arguments: 1...30) func seesABox(_ seed: UInt64) throws {
    var random = SeededRandom(seed: seed)
    let box = CGRect(
      x: 80, y: 90, width: .random(in: 40...250, using: &random),
      height: .random(in: 25...200, using: &random))
    var corners = [
      CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY),
      CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY),
    ]
    if seed % 2 == 0 { corners.reverse() }
    let start = corners[0]
    let overshoot = start + (corners[1] - start) * (seed % 3 == 0 ? 0.08 : 0)
    let hand = rough(
      path(corners + [start, overshoot]), seed: seed, wobble: 0.015,
      size: min(box.width, box.height))
    guard case .box(let rect) = CleanShape(hand) else {
      Issue.record("\(box.size) became \(String(describing: CleanShape(hand)))")
      return
    }
    let off = min(box.width, box.height) * 0.06 + 1
    #expect(abs(rect.minX - box.minX) < off && abs(rect.maxX - box.maxX) < off)
    #expect(abs(rect.minY - box.minY) < off && abs(rect.maxY - box.maxY) < off)
  }

  @Test(arguments: 1...30) func seesALineAndAnArrow(_ seed: UInt64) throws {
    var random = SeededRandom(seed: seed)
    let angle = CGFloat.random(in: 0...6.28, using: &random)
    let reach = CGFloat.random(in: 40...300, using: &random)
    let ahead = CGPoint(x: cos(angle), y: sin(angle))
    let aside = CGPoint(x: -ahead.y, y: ahead.x)
    let tail = CGPoint(x: 300, y: 300)
    let tip = tail + ahead * reach
    let line = rough(path([tail, tip]), seed: seed, wobble: 0.01, size: reach)
    guard case .line(let a, let b) = CleanShape(line) else {
      Issue.record("A line became \(String(describing: CleanShape(line)))")
      return
    }
    #expect(a.distance(to: tail) < reach * 0.05 + 2 && b.distance(to: tip) < reach * 0.05 + 2)

    let barb = min(reach * 0.25, 30)
    let left = tip - ahead * barb + aside * (barb * 0.7)
    let right = tip - ahead * barb - aside * (barb * 0.7)
    let arrow = rough(path([tail, tip, left, tip, right]), seed: seed, wobble: 0.004, size: reach)
    guard case .arrow(let from, let to) = CleanShape(arrow) else {
      Issue.record("An arrow became \(String(describing: CleanShape(arrow)))")
      return
    }
    #expect(from.distance(to: tail) < reach * 0.05 + 2 && to.distance(to: tip) < reach * 0.05 + 3)
  }

  @Test func makesANearlyLevelLineLevel() {
    let hand = path([CGPoint(x: 50, y: 100), CGPoint(x: 250, y: 104)])
    #expect(
      CleanShape(hand) == .line(from: CGPoint(x: 50, y: 102), to: CGPoint(x: 250, y: 102)))
  }

  /// None of these is clearly a shape, so each has to stay as it was drawn.
  @Test(arguments: [
    "dot", "hook", "c", "s", "zigzag", "spiral", "eight", "triangle", "diamond", "check", "wave",
    "star", "cross", "half", "scribble", "seven", "bow", "m", "heart",
  ])
  func leavesOtherStrokesAlone(_ name: String) {
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 100 + x, y: 100 + y) }
    let strokes: [String: [CGPoint]] = [
      "dot": path([p(0, 0), p(3, 2), p(0, 3)], step: 1),
      "hook": path([p(0, 0), p(100, 0), p(80, 20)]),
      "c": arc(100, 120, from: 0.8, turns: 0.75),
      "s": (0...80).map { p(40 * sin(CGFloat($0) / 80 * 6.28), CGFloat($0)) },
      "zigzag": path([p(0, 0), p(20, 60), p(40, 0), p(60, 60), p(80, 0)]),
      "spiral": arc(140, 140, from: 0, turns: 2.5, inward: 0.8),
      "eight": (0...90).map {
        let t = CGFloat($0) / 90 * 6.28
        return p(50 * sin(t * 2), 60 * sin(t))
      },
      "triangle": path([p(0, 0), p(100, 0), p(50, 90), p(0, 0)]),
      "diamond": path([p(50, 0), p(100, 50), p(50, 100), p(0, 50), p(50, 0)]),
      "check": path([p(0, 40), p(25, 0), p(90, 110)]),
      "wave": (0...120).map { p(CGFloat($0) * 1.5, 10 * sin(CGFloat($0) / 8)) },
      "star": path([p(20, 0), p(50, 100), p(80, 0), p(0, 65), p(100, 65), p(20, 0)]),
      "cross": path([p(0, 0), p(80, 80), p(80, 0), p(0, 80)]),
      "half": arc(120, 120, from: 0, turns: 0.5) + [CGPoint(x: 260, y: 300)],
      "scribble": path([p(0, 0), p(80, 6), p(4, 14), p(84, 20), p(6, 30), p(80, 34), p(2, 4)]),
      "seven": path([p(0, 100), p(60, 100), p(20, 0)]),
      "bow": (0...60).map { p(CGFloat($0) * 2, 18 * sin(CGFloat($0) / 60 * 3.14)) },
      "m": path([p(0, 0), p(0, 60), p(30, 20), p(60, 60), p(60, 0)]),
      "heart": path([p(50, 0), p(0, 60), p(20, 90), p(50, 70), p(80, 90), p(100, 60), p(50, 0)]),
    ]
    #expect(strokes[name].flatMap { CleanShape($0) } == nil)
  }

  @Test func keepsTheMarkTheSame() throws {
    let points = path([CGPoint(x: 50, y: 100), CGPoint(x: 250, y: 100)])
    let mark = Mark.pen(points, ink: .black, width: 4)
    let clean = try #require(CleanShape(points)).mark(insteadOf: mark)
    #expect(clean.id == mark.id && clean.ink == .black && clean.width == 4)
    #expect(clean.kind == .line(from: CGPoint(x: 50, y: 100), to: CGPoint(x: 250, y: 100)))
  }

  @Test func survivesPointsThatCannotBe() {
    #expect(CleanShape([]) == nil)
    #expect(CleanShape([CGPoint(x: CGFloat.nan, y: 0), .zero]) == nil)
    #expect(CleanShape(Array(repeating: .zero, count: 50)) == nil)
  }
}
