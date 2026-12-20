import CoreGraphics

/// A shape with more corners than a box: a star, a hexagon or a speech bubble.
public struct Figure: Equatable, Sendable, Codable {
  public enum Form: String, Sendable, Codable, CaseIterable {
    case star, hexagon, bubble
  }

  public var form: Form
  public var rect: CGRect
  /// Which way it points, if the page was turned under it.
  public internal(set) var turn = QuarterTurn.none

  public init(_ form: Form, in rect: CGRect) {
    self.form = form
    self.rect = rect
  }

  /// Its outline in another rect, such as one that leaves room for half of the line.
  public func path(in rect: CGRect) -> CGPath {
    let box = turn.size(rect.size)
    let path = CGMutablePath()
    let place = turn.placing(box, in: rect)
    switch form {
    case .star:
      path.addLines(between: Self.star.map { CGPoint(x: $0.x * box.width, y: $0.y * box.height) }, transform: place)
      path.closeSubpath()
    case .hexagon:
      let corners: [(CGFloat, CGFloat)] = [(0.25, 0), (0.75, 0), (1, 0.5), (0.75, 1), (0.25, 1), (0, 0.5)]
      path.addLines(between: corners.map { CGPoint(x: $0.0 * box.width, y: $0.1 * box.height) }, transform: place)
      path.closeSubpath()
    case .bubble: addBubble(to: path, box, place)
    }
    return path
  }

  /// Five points that reach all four sides of the box.
  private static let star: [CGPoint] = {
    let points = (0..<10).map { index -> CGPoint in
      let angle = CGFloat.pi / 2 + CGFloat(index) * .pi / 5
      let reach: CGFloat = index.isMultiple(of: 2) ? 1 : 0.42
      return CGPoint(x: cos(angle) * reach, y: sin(angle) * reach)
    }
    let area = points.bounds
    return points.map { CGPoint(x: ($0.x - area.minX) / area.width, y: ($0.y - area.minY) / area.height) }
  }()

  /// Round corners, and a tail at the lower left.
  private func addBubble(to path: CGMutablePath, _ box: CGSize, _ place: CGAffineTransform) {
    let tail = box.height * 0.24
    let (low, high, right) = (tail, box.height, box.width)
    let radius = min((high - low) * 0.32, right * 0.3)
    let foot = (from: right * 0.2, to: right * 0.38)
    path.move(to: CGPoint(x: max(foot.from, radius), y: low), transform: place)
    path.addLine(to: CGPoint(x: right * 0.12, y: 0), transform: place)
    path.addLine(to: CGPoint(x: max(foot.to, radius + right * 0.1), y: low), transform: place)
    for (corner, next) in [
      (CGPoint(x: right, y: low), CGPoint(x: right, y: high)), (CGPoint(x: right, y: high), CGPoint(x: 0, y: high)),
      (CGPoint(x: 0, y: high), CGPoint(x: 0, y: low)), (CGPoint(x: 0, y: low), CGPoint(x: right, y: low)),
    ] {
      path.addArc(tangent1End: corner, tangent2End: next, radius: radius, transform: place)
    }
    path.closeSubpath()
  }
}

extension CGPath {
  /// Points along it, near enough to each other that straight lines between them can stand for it.
  var points: [CGPoint] {
    var points: [CGPoint] = []
    applyWithBlock { element in
      let given = element.pointee.points
      let from = points.last ?? .zero
      switch element.pointee.type {
      case .moveToPoint, .addLineToPoint: points.append(given[0])
      case .addQuadCurveToPoint:
        for step in 1...8 {
          let t = CGFloat(step) / 8
          let (a, b, c) = ((1 - t) * (1 - t), 2 * t * (1 - t), t * t)
          points.append(
            CGPoint(x: a * from.x + b * given[0].x + c * given[1].x, y: a * from.y + b * given[0].y + c * given[1].y))
        }
      case .addCurveToPoint:
        for step in 1...8 {
          let t = CGFloat(step) / 8
          let (a, b, c, d) = (pow(1 - t, 3), 3 * t * pow(1 - t, 2), 3 * t * t * (1 - t), t * t * t)
          points.append(
            CGPoint(
              x: a * from.x + b * given[0].x + c * given[1].x + d * given[2].x,
              y: a * from.y + b * given[0].y + c * given[1].y + d * given[2].y))
        }
      case .closeSubpath: if let first = points.first { points.append(first) }
      @unknown default: break
      }
    }
    return points
  }
}
