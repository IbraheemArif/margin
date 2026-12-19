import CoreGraphics

/// A path while it is being built, already in upright page space.
struct DrawnPath {
  struct Segment {
    var from: CGPoint
    var to: CGPoint
    var bends: [CGPoint] = []

    private var width: CGFloat { abs(to.x - from.x) }
    private var height: CGFloat { abs(to.y - from.y) }
    var isLevel: Bool { bends.isEmpty && height <= min(1, max(0.25, width * 0.004)) && width > height }
    var isUpright: Bool { bends.isEmpty && width <= min(1, max(0.25, height * 0.004)) && height > width }
    var bounds: CGRect {
      bends.reduce(CGRect(origin: from, size: .zero).union(CGRect(origin: to, size: .zero))) {
        $0.union(CGRect(origin: $1, size: .zero))
      }
    }

    /// Along its bends, so never less than it really is.
    var length: CGFloat {
      var from = self.from
      var length: CGFloat = 0
      for point in bends + [to] {
        length += hypot(point.x - from.x, point.y - from.y)
        from = point
      }
      return length
    }

    /// From the lowest to the highest point, near enough. The bends of a curve lie outside it.
    var reach: ClosedRange<CGFloat> {
      var low = min(from.y, to.y)
      var high = max(from.y, to.y)
      guard let first = bends.first, let second = bends.last else { return low...high }
      for t in [0.25, 0.5, 0.75] as [CGFloat] {
        let s = 1 - t
        let ends = s * s * s * from.y + t * t * t * to.y
        let y = ends + 3 * s * s * t * first.y + 3 * s * t * t * second.y
        low = min(low, y)
        high = max(high, y)
      }
      return low...high
    }
  }

  struct Part {
    var segments: [Segment] = []
    var bounds = CGRect.null
    var hasCurves: Bool { segments.contains { !$0.bends.isEmpty } }

    var isBox: Bool {
      guard segments.count <= 8 else { return false }
      let drawn = segments.filter { $0.from != $0.to }
      guard drawn.count == 4 || drawn.count == 5 || drawn.count == 3 else { return false }
      return drawn.allSatisfy { $0.isLevel || $0.isUpright } && bounds.width > 0 && bounds.height > 0
        && drawn.contains(where: \.isLevel) && drawn.contains(where: \.isUpright)
    }

    /// A box with round corners, a circle, or neither.
    var roundShape: Frame.Shape? {
      // Browsers put a round corner together from eight short curves.
      guard segments.count >= 4, segments.count <= 72, hasCurves, bounds.width >= 4, bounds.height >= 4,
        let first = segments.first, let last = segments.last,
        hypot(first.from.x - last.to.x, first.from.y - last.to.y) < 1
      else { return nil }
      let straight = segments.filter { $0.bends.isEmpty && $0.from != $0.to }
      // The sides of a circle may be a little flat.
      if straight.allSatisfy({ $0.length < bounds.width * 0.15 }) {
        let middle = bounds.middle
        guard abs(bounds.width - bounds.height) < bounds.width * 0.15 else { return nil }
        let radius = (bounds.width + bounds.height) / 4
        let isRound = segments.allSatisfy {
          abs(hypot($0.to.x - middle.x, $0.to.y - middle.y) - radius) < radius * 0.12
        }
        return isRound ? .circle : nil
      }
      guard straight.allSatisfy({ $0.isLevel || $0.isUpright }) else { return nil }
      let onEdge = straight.allSatisfy { segment in
        let area = segment.bounds
        return segment.isLevel
          ? min(abs(area.midY - bounds.minY), abs(area.midY - bounds.maxY)) < 0.5
          : min(abs(area.midX - bounds.minX), abs(area.midX - bounds.maxX)) < 0.5
      }
      let width = straight.filter(\.isLevel).reduce(0) { $0 + $1.bounds.width }
      let height = straight.filter(\.isUpright).reduce(0) { $0 + $1.bounds.height }
      // Anything less is a pill, a speech bubble or a letter. The corners of a small tick box may take up more.
      let isSmallSquare = max(bounds.width, bounds.height) <= 24 && abs(bounds.width - bounds.height) < 1
      let least: CGFloat = isSmallSquare ? 0.5 : 0.8
      let isSquareEnough = width >= bounds.width * least && height >= bounds.height * 0.4
      return onEdge && isSquareEnough ? .rounded : nil
    }
  }

  private(set) var parts: [Part] = []
  private var start = CGPoint.zero
  private var current = CGPoint.zero

  mutating func move(to point: CGPoint) {
    if parts.last?.segments.isEmpty != true { parts.append(Part()) }
    start = point
    current = point
  }

  mutating func line(to point: CGPoint) { add(Segment(from: current, to: point)) }

  mutating func curve(to point: CGPoint, by bends: [CGPoint]) { add(Segment(from: current, to: point, bends: bends)) }

  mutating func close() {
    guard parts.last?.segments.isEmpty == false else { return }
    if hypot(current.x - start.x, current.y - start.y) > 0.01 { add(Segment(from: current, to: start)) }
    current = start
    parts.append(Part())
  }

  private mutating func add(_ segment: Segment) {
    if parts.isEmpty { parts.append(Part()) }
    parts[parts.count - 1].segments.append(segment)
    parts[parts.count - 1].bounds = parts[parts.count - 1].bounds.union(segment.bounds)
    current = segment.to
  }
}
