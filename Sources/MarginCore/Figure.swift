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
    let right = box.width
    let body = CGRect(x: 0, y: tail, width: right, height: box.height - tail)
    let radius = min(body.height * 0.32, right * 0.28)
    // The tail stands on the straight part between the two corners.
    let start = max(right * 0.2, radius * CGMutablePath.cornerReach)
    path.move(to: CGPoint(x: start, y: tail), transform: place)
    path.addLine(to: CGPoint(x: right * 0.12, y: 0), transform: place)
    path.addLine(to: CGPoint(x: max(right * 0.38, start + right * 0.1), y: tail), transform: place)
    path.addContinuousCorners(of: body, radius: radius, place)
    path.closeSubpath()
  }
}

extension CGMutablePath {
  /// How far a corner reaches along each side, for a radius of 1. An arc would reach 1.
  static let cornerReach: CGFloat = 1.528665

  /// The four corners of a box and the sides between them, from the end of the lower side to its beginning. They bend like
  /// all others in the app: the curve begins softly, and isn't an arc.
  func addContinuousCorners(of box: CGRect, radius: CGFloat, _ place: CGAffineTransform = .identity) {
    let radius = min(radius, min(box.width, box.height) / 2 / Self.cornerReach)
    // Along the side that comes to a corner, and up the one that leaves it, in radii from the corner.
    let bend: [(CGFloat, CGFloat)] = [
      (1.088493, 0), (0.868407, 0), (0.631494, 0.074911), (0.372824, 0.169060), (0.169060, 0.372824),
      (0.074911, 0.631494), (0, 0.868407), (0, 1.088493), (0, Self.cornerReach),
    ]
    let corners: [(at: CGPoint, back: CGVector, on: CGVector)] = [
      (CGPoint(x: box.maxX, y: box.minY), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: 1)),
      (CGPoint(x: box.maxX, y: box.maxY), CGVector(dx: 0, dy: -1), CGVector(dx: -1, dy: 0)),
      (CGPoint(x: box.minX, y: box.maxY), CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: -1)),
      (CGPoint(x: box.minX, y: box.minY), CGVector(dx: 0, dy: 1), CGVector(dx: 1, dy: 0)),
    ]
    for corner in corners {
      func point(_ back: CGFloat, _ on: CGFloat) -> CGPoint {
        CGPoint(
          x: corner.at.x + (corner.back.dx * back + corner.on.dx * on) * radius,
          y: corner.at.y + (corner.back.dy * back + corner.on.dy * on) * radius)
      }
      let begin = point(Self.cornerReach, 0)
      if isEmpty { move(to: begin, transform: place) } else { addLine(to: begin, transform: place) }
      let points = bend.map { point($0.0, $0.1) }
      for index in stride(from: 0, to: points.count, by: 3) {
        addCurve(to: points[index + 2], control1: points[index], control2: points[index + 1], transform: place)
      }
    }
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
