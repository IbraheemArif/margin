import CoreGraphics

/// Moves the straight lines of an icon onto whole pixels. Curves and slanted lines stay where they were drawn.
enum PixelFit {
  /// A width that fills whole pixels, never less than one.
  static func width(_ width: CGFloat, scale: CGFloat) -> CGFloat {
    // Exact halves go down: at 1x a line of one and a half reads better at one, beside medium text.
    max(1, (width * scale - 0.01).rounded()) / scale
  }

  /// The nearest centre for a line of that width which puts both its edges between pixels.
  static func centre(_ value: CGFloat, width: CGFloat, scale: CGFloat) -> CGFloat {
    let isEven = Int((width * scale).rounded()).isMultiple(of: 2)
    let pixels = value * scale
    return (isEven ? pixels.rounded() : pixels.rounded(.down) + 0.5) / scale
  }

  /// Snaps every point where a level or upright line ends.
  ///
  /// - Parameter isCutSquare: True for lines without round ends. Those end between pixels too.
  static func fit(_ path: CGPath, width: CGFloat, scale: CGFloat, isCutSquare: Bool) -> CGPath {
    var elements: [(type: CGPathElementType, points: [CGPoint])] = []
    path.applyWithBlock { element in
      let count =
        switch element.pointee.type {
        case .moveToPoint, .addLineToPoint: 1
        case .addQuadCurveToPoint: 2
        case .addCurveToPoint: 3
        default: 0
        }
      elements.append((element.pointee.type, (0..<count).map { element.pointee.points[$0] }))
    }
    let points = elements.map { $0.points.last ?? .zero }
    var fitted = points
    var subpathStart = 0

    func across(_ value: CGFloat) -> CGFloat { centre(value, width: width, scale: scale) }
    // A round end reaches half a width further, so it is placed like the line itself.
    func along(_ value: CGFloat) -> CGFloat { isCutSquare ? (value * scale).rounded() / scale : across(value) }

    func align(_ first: Int, _ second: Int) {
      let isLevel = abs(points[first].y - points[second].y) < 0.001
      let isUpright = abs(points[first].x - points[second].x) < 0.001
      guard isLevel || isUpright else { return }
      for index in [first, second] {
        let point = points[index]
        fitted[index] = CGPoint(
          x: isLevel ? along(point.x) : across(point.x), y: isLevel ? across(point.y) : along(point.y))
      }
    }
    for index in elements.indices {
      switch elements[index].type {
      case .moveToPoint: subpathStart = index
      case .addLineToPoint: align(index - 1, index)
      case .closeSubpath: align(index - 1, subpathStart)
      default: break
      }
    }

    let result = CGMutablePath()
    for (index, element) in elements.enumerated() {
      switch element.type {
      case .moveToPoint: result.move(to: fitted[index])
      case .addLineToPoint: result.addLine(to: fitted[index])
      case .addQuadCurveToPoint: result.addQuadCurve(to: fitted[index], control: element.points[0])
      case .addCurveToPoint:
        result.addCurve(to: fitted[index], control1: element.points[0], control2: element.points[1])
      case .closeSubpath: result.closeSubpath()
      @unknown default: break
      }
    }
    return result
  }
}
