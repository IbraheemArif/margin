import AppKit

/// Where the pages lie in the strip, and where they make room. Positions are from the top of the list.
public struct PageStripLayout: Equatable, Sendable {
  /// The height of each page with the number under it.
  public let heights: [CGFloat]
  public let spacing: CGFloat

  public init(heights: [CGFloat], spacing: CGFloat) {
    self.heights = heights
    self.spacing = spacing
  }

  public var total: CGFloat { heights.reduce(0, +) + spacing * CGFloat(max(heights.count - 1, 0)) }

  /// The top of every page while nothing is moving.
  public var tops: [CGFloat] {
    var top: CGFloat = 0
    return heights.map { height in
      defer { top += height + spacing }
      return top
    }
  }

  /// How far each page moves to make a gap.
  ///
  /// - Parameters:
  ///   - lifted: The pages being carried. Their own places close up.
  ///   - gap: Where the gap opens, counted among the pages that stay.
  ///   - room: How high the gap is, without the space round it. Nil makes no gap.
  public func offsets(lifted: Set<Int>, gap: Int, room: CGFloat?) -> [CGFloat] {
    var offsets: [CGFloat] = []
    var closed: CGFloat = 0
    var staying = 0
    for (index, height) in heights.enumerated() {
      if lifted.contains(index) {
        offsets.append(0)
        closed += height + spacing
      } else {
        let opened = room.map { staying >= gap ? $0 + spacing : 0 } ?? 0
        offsets.append(opened - closed)
        staying += 1
      }
    }
    return offsets
  }

  /// The top of the gap itself.
  public func gapTop(lifted: Set<Int>, gap: Int) -> CGFloat {
    let staying = heights.indices.filter { !lifted.contains($0) }
    return staying.prefix(gap).reduce(0) { $0 + heights[$1] + spacing }
  }

  /// The gap nearest to a point, counted among the pages that stay.
  ///
  /// A page gives way when the point passes its middle in the list as it lies without the carried pages, so the
  /// answer doesn't flicker while the pages are still moving.
  public func gap(at y: CGFloat, lifted: Set<Int>) -> Int {
    var top: CGFloat = 0
    var gap = 0
    for (index, height) in heights.enumerated() where !lifted.contains(index) {
      if y < top + height / 2 { return gap }
      top += height + spacing
      gap += 1
    }
    return gap
  }

  /// How high the gap must be for these pages.
  public func room(for lifted: Set<Int>) -> CGFloat {
    let carried = lifted.filter { heights.indices.contains($0) }
    return carried.reduce(0) { $0 + heights[$1] } + spacing * CGFloat(max(carried.count - 1, 0))
  }

  /// The order after the carried pages land in a gap.
  public static func order(count: Int, moving lifted: Set<Int>, to gap: Int) -> [Int] {
    var staying = (0..<count).filter { !lifted.contains($0) }
    let carried = (0..<count).filter { lifted.contains($0) }
    staying.insert(contentsOf: carried, at: min(max(gap, 0), staying.count))
    return staying
  }
}

/// Where the pages lie that are left out, one under the other, from the top of their place.
struct StayingLayout: Equatable {
  static let edge: CGFloat = 12
  static let spacing: CGFloat = 14
  static let foot: CGFloat = 16

  let heights: [CGFloat]
  /// The height of the words over them.
  let title: CGFloat

  var tops: [CGFloat] {
    var top = Self.edge + title + 10
    return heights.map { height in
      defer { top += height + Self.spacing }
      return top
    }
  }

  var height: CGFloat { (tops.last ?? 0) + (heights.last ?? 0) + Self.foot }
}

/// Which pages can be seen, counted through those that are left out after the others. Whoever scrolls asks for it with every
/// step, so everything is worked out beforehand.
struct InSight: Sendable {
  private let places: [(top: CGFloat, bottom: CGFloat)]

  /// - Parameter below: Where the place of those that are left out begins.
  init(_ pages: PageStripLayout, _ staying: StayingLayout, _ below: CGFloat) {
    places =
      zip(pages.tops, pages.heights).map { ($0, $0 + $1) }
      + zip(staying.tops, staying.heights).map { (below + $0, below + $0 + $1) }
  }

  func pages(from top: CGFloat, to bottom: CGFloat) -> Range<Int> {
    let first = first { $0.bottom > top }
    return first..<max(first, self.first { $0.top >= bottom })
  }

  /// They lie one under the other, so half of them can be ruled out with each look.
  private func first(where isPast: ((top: CGFloat, bottom: CGFloat)) -> Bool) -> Int {
    var (low, high) = (0, places.count)
    while low < high {
      let middle = (low + high) / 2
      if isPast(places[middle]) { high = middle } else { low = middle + 1 }
    }
    return low
  }
}

/// The name of that place and the words under it. Where the first page lies depends on how many lines they take, so they
/// are measured before they are drawn.
struct StayingWords: Equatable {
  static let spacing: CGFloat = 4
  static let lineSpacing: CGFloat = 2

  let titleFont: NSFont
  let noteFont: NSFont
  let titleHeight: CGFloat
  let noteHeight: CGFloat
  /// From both sides of the place.
  static let side: CGFloat = 6

  /// - Parameter width: Of the place.
  @MainActor
  init(size: PagesSize, width: CGFloat, textScale: CGFloat) {
    titleFont = SystemFont.nsFont(size: 12 * textScale, weight: 590)
    noteFont = .systemFont(ofSize: size.words * textScale)
    let words = Words.current.pages
    let room = width - 2 * Self.side
    titleHeight = Self.height(of: words.leftOut, titleFont, room)
    noteHeight = Self.height(of: words.leftOutNote, noteFont, room)
  }

  /// Of both, as they stand over the pages.
  var height: CGFloat { titleHeight + Self.spacing + noteHeight }

  private static func height(of text: String, _ font: NSFont, _ width: CGFloat) -> CGFloat {
    let style = NSMutableParagraphStyle()
    style.lineSpacing = lineSpacing
    let room = CGSize(width: width, height: .greatestFiniteMagnitude)
    return ceil(
      (text as NSString).boundingRect(
        with: room, options: [.usesLineFragmentOrigin, .usesFontLeading],
        attributes: [.font: font, .paragraphStyle: style]
      ).height)
  }
}

/// Which pages are chosen. Most of the time none is, and what is done to a page is done to the one that is open.
public enum PageSelection {
  public enum Click: Sendable {
    /// Only goes to the page, and lets go of the chosen ones.
    case plain
    /// With Command: adds one page, or takes it out.
    case toggle
    /// With Shift: everything from where it began to here.
    case extend
  }

  /// - Parameter anchor: The page where choosing began, which is the open one as long as none is chosen.
  public static func clicked<ID: Hashable>(
    _ id: ID, _ click: Click, in order: [ID], selection: Set<ID>, anchor: ID?
  ) -> Set<ID> {
    switch click {
    case .plain:
      return []
    case .toggle:
      // The first one is added to the page that is open, which looks chosen already.
      return selection.isEmpty ? Set([anchor, id].compactMap { $0 }) : selection.symmetricDifference([id])
    case .extend:
      guard let anchor, let start = order.firstIndex(of: anchor), let end = order.firstIndex(of: id) else {
        return [id]
      }
      return Set(order[min(start, end)...max(start, end)])
    }
  }
}
