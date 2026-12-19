import CoreGraphics

/// Words that were marked with the highlighter, one area for each line they go on in.
public struct Highlight: Equatable, Sendable, Codable {
  /// On the page as it is seen, in the order the lines are read.
  public internal(set) var areas: [CGRect]
  /// Which way the lines run, if the page was turned under them.
  public internal(set) var turn: QuarterTurn

  public init(_ areas: [CGRect], turn: QuarterTurn = .none) {
    self.areas = areas
    self.turn = turn
  }

  /// All of them as one shape, so that it isn't darker where two lines touch.
  public var path: CGPath {
    let path = CGMutablePath()
    for area in areas { path.addRect(area) }
    return path
  }

  /// Where the first line begins and the last one ends, half way up each.
  public var ends: (start: CGPoint, end: CGPoint)? {
    places { (CGPoint(x: $0.minX, y: $0.midY), CGPoint(x: $1.maxX, y: $1.midY)) }
  }

  /// The places to take hold of it: over its first letter and under its last one, where they cover
  /// neither.
  var corners: (start: CGPoint, end: CGPoint)? {
    places { (CGPoint(x: $0.minX, y: $0.maxY), CGPoint(x: $1.maxX, y: $1.minY)) }
  }

  private func places(_ choose: (CGRect, CGRect) -> (CGPoint, CGPoint)) -> (
    start: CGPoint, end: CGPoint
  )? {
    guard let first = areas.first, let last = areas.last else { return nil }
    let upright = turn.aboutOrigin.inverted()
    let (start, end) = choose(first.applying(upright), last.applying(upright))
    return (start.applying(turn.aboutOrigin), end.applying(turn.aboutOrigin))
  }

  /// Lets the first line begin, or the last one end, somewhere else.
  func stretched(_ handle: Mark.Handle, to point: CGPoint) -> Highlight {
    guard let index = handle == .start ? areas.indices.first : areas.indices.last else {
      return self
    }
    let place = point.applying(turn.aboutOrigin.inverted())
    var line = areas[index].applying(turn.aboutOrigin.inverted())
    let least = min(line.width, 2)
    let (from, to) =
      handle == .start
      ? (min(place.x, line.maxX - least), line.maxX) : (line.minX, max(place.x, line.minX + least))
    line = CGRect(x: from, y: line.minY, width: to - from, height: line.height)
    var changed = self
    changed.areas[index] = line.applying(turn.aboutOrigin)
    return changed
  }
}
