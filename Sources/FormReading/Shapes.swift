import CoreGraphics

/// A straight printed line, level or upright.
struct Rule {
  enum Source {
    case drawn
    /// A run of underscores.
    case underscores
    /// A row of dots.
    case dots
    case scanned
    /// Where a dark area ends. Nothing can be written on it, but it closes a cell like any other line.
    case edge
  }

  /// Where it runs: along x for a level line, along y for an upright one.
  var lo: CGFloat
  var hi: CGFloat
  /// Its two edges across: bottom and top for a level line, left and right for an upright one.
  var near: CGFloat
  var far: CGFloat
  var source: Source = .drawn
  var isBroken = false
  /// One of several equal lines in a row, such as one for each letter. Never joined with the next.
  var isSeparate = false
  /// Dark from end to end. The feet of bold letters can look like a line, but not like this.
  var isSolid = true
  /// How much it climbs from `lo` to `hi`, for each point along. Only scans have any.
  var slope: CGFloat = 0

  var length: CGFloat { hi - lo }
  var across: CGFloat { (near + far) / 2 }
  var thickness: CGFloat { far - near }
  var along: ClosedRange<CGFloat> { lo...max(lo, hi) }

  func levelRect() -> CGRect { CGRect(x: lo, y: near, width: length, height: thickness) }
}

/// A closed shape someone could write in.
struct Frame {
  enum Shape {
    case square, rounded, circle
  }

  /// The space inside the printed edge.
  var rect: CGRect
  var shape: Shape = .square
  var isShaded = false
  /// The space between two typed brackets.
  var isTyped = false
}

/// A picture on the page.
struct Shown {
  var area: CGRect
  /// What was drawn later has a higher number, letters included.
  var order: Int
  var hidesWhatIsBelow = true
}

/// Letters that were set with one instruction.
struct Typed {
  /// Where the first of them stands.
  var place: CGPoint
  var count: Int
  /// Set without colour. Programs that recognize the words of a scan put them on the page this way.
  var isHidden: Bool
  var order: Int
}

/// Everything printed on a page that isn't a word.
struct Shapes {
  /// Level lines and upright lines.
  var level: [Rule] = []
  var upright: [Rule] = []
  /// Closed shapes that don't come apart into straight lines: round corners, circles.
  var frames: [Frame] = []
  var fills: [Frame] = []
  var pictures: [Shown] = []
  var typed: [Typed] = []
  /// What the system will need to draw them, in nanoseconds. See ``Effort``.
  var effort: Double = 0
  /// Where anything slanted or curved was drawn: graphs, notes, logos.
  var drawings: [CGRect] = []

  var count: Int { level.count + upright.count + frames.count + fills.count + drawings.count + pictures.count }
}

/// Finds things by area without looking at all of them.
struct Bands<Element> {
  private let height: CGFloat = 24
  private var bands: [Int: [Int]] = [:]
  private let elements: [(rect: CGRect, element: Element)]

  init(_ elements: [Element], rect: (Element) -> CGRect) {
    self.elements = elements.map { (rect($0), $0) }
    for (index, entry) in self.elements.enumerated() {
      // Page sides are limited, so this is never a long loop.
      for band in range(of: entry.rect) { bands[band, default: []].append(index) }
    }
  }

  private func range(of rect: CGRect) -> ClosedRange<Int> {
    let limit = Limits.pageSide * 2
    let low = Int((max(-limit, min(limit, rect.minY)) / height).rounded(.down))
    let high = Int((max(-limit, min(limit, rect.maxY)) / height).rounded(.down))
    return low...max(low, high)
  }

  func touching(_ area: CGRect) -> [Element] {
    var seen = Set<Int>()
    var found: [Int] = []
    for band in range(of: area) {
      for index in bands[band] ?? [] {
        let rect = elements[index].rect
        guard rect.minX <= area.maxX, rect.maxX >= area.minX, rect.minY <= area.maxY, rect.maxY >= area.minY,
          seen.insert(index).inserted
        else { continue }
        found.append(index)
      }
    }
    return found.sorted().map { elements[$0].element }
  }
}
