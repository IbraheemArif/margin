import CoreGraphics
import Foundation

/// Rubs out ink, as finely as a small eraser does: a line that it goes across is in two pieces afterwards.
public struct Eraser: Sendable {
  public var radius: CGFloat

  public init(radius: CGFloat = 5) { self.radius = radius }

  /// What is left after it went straight from one place to another.
  public func rub(_ strokes: [InkStroke], from start: CGPoint, to end: CGPoint) -> [InkStroke] {
    strokes.flatMap { stroke in
      let points = stroke.points
      guard points.contains(where: { reaches($0, start, end) }) || crosses(points, start, end) else { return [stroke] }
      var pieces: [[InkPoint]] = [[]]
      for point in closer(points, start, end) {
        if reaches(point, start, end) {
          if pieces.last?.isEmpty == false { pieces.append([]) }
        } else {
          pieces[pieces.count - 1].append(point)
        }
      }
      // A crumb that is left is nothing anybody drew.
      return pieces.filter { length(of: $0) > 1.5 }.map { InkStroke(points: $0) }
    }
  }

  private func reaches(_ point: InkPoint, _ start: CGPoint, _ end: CGPoint) -> Bool {
    distance(CGPoint(x: point.x, y: point.y), start, end) <= radius + point.width / 2
  }

  /// A quick line has its points far apart, and the eraser can go between two of them.
  private func crosses(_ points: [InkPoint], _ start: CGPoint, _ end: CGPoint) -> Bool {
    zip(points, points.dropFirst()).contains { a, b in isNear(a, b, start, end) }
  }

  /// Whether the eraser may touch the piece between two points. It can say yes too often, but never no by mistake.
  private func isNear(_ a: InkPoint, _ b: InkPoint, _ start: CGPoint, _ end: CGPoint) -> Bool {
    let middle = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    return distance(middle, start, end) <= radius + max(a.width, b.width) / 2 + hypot(b.x - a.x, b.y - a.y) / 2
  }

  /// The same line with more points where the eraser is, so that it is cut there and not at the next point.
  private func closer(_ points: [InkPoint], _ start: CGPoint, _ end: CGPoint) -> [InkPoint] {
    guard var last = points.first else { return [] }
    var all = [last]
    for point in points.dropFirst() {
      let steps = isNear(last, point, start, end) ? Int(min(hypot(point.x - last.x, point.y - last.y), 2_000)) : 0
      for step in 1..<max(steps, 1) {
        let share = Double(step) / Double(steps)
        all.append(
          InkPoint(
            x: last.x + (point.x - last.x) * share, y: last.y + (point.y - last.y) * share,
            width: last.width + (point.width - last.width) * share))
      }
      all.append(point)
      last = point
    }
    return all
  }

  private func length(of points: [InkPoint]) -> CGFloat {
    zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
  }

  private func distance(_ point: CGPoint, _ start: CGPoint, _ end: CGPoint) -> CGFloat {
    let (across, up) = (end.x - start.x, end.y - start.y)
    let square = across * across + up * up
    let share = square == 0 ? 0 : min(max(((point.x - start.x) * across + (point.y - start.y) * up) / square, 0), 1)
    return hypot(point.x - start.x - across * share, point.y - start.y - up * share)
  }
}
