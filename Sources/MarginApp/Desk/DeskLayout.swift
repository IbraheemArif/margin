import CoreGraphics
import MarginCore
import MarginUI

/// Where the pages lie on the desk, and the margin beside them. It is arithmetic and nothing else.
///
/// The desk is measured from its top left corner, in points of the screen. Pages are measured from
/// their own bottom left corner, in points of the page.
public struct DeskLayout: Equatable, Sendable {
  public struct Sheet: Equatable, Sendable {
    public let id: Page.ID
    /// Of the page, in its own points.
    public let size: CGSize
    public let frame: CGRect

    /// Points of the desk for one point of the page. The frame is made of whole pixels, so this is
    /// a hair off the zoom.
    public var scale: CGSize {
      CGSize(width: frame.width / size.width, height: frame.height / size.height)
    }

    public func onPage(_ point: CGPoint) -> CGPoint {
      CGPoint(
        x: (point.x - frame.minX) / scale.width, y: (frame.maxY - point.y) / scale.height)
    }

    public func onDesk(_ point: CGPoint) -> CGPoint {
      CGPoint(
        x: frame.minX + point.x * scale.width, y: frame.maxY - point.y * scale.height)
    }

    public func onDesk(_ rect: CGRect) -> CGRect {
      CGRect(
        x: frame.minX + rect.minX * scale.width, y: frame.maxY - rect.maxY * scale.height,
        width: rect.width * scale.width, height: rect.height * scale.height)
    }
  }

  public let zoom: CGFloat
  /// What can be seen of the desk at once: everything right of the small pages and under the bar. Where the margin stands
  /// alone, it begins where this ends.
  public let viewport: CGSize
  /// There is no room for the margin beside the paper. It stands at the right edge of the window, from top to bottom, and
  /// the paper has what is left of it for itself.
  public let marginStands: Bool
  /// What stands at the right edge in this way, the margin or the last look: the paper ends where it begins. Nothing if
  /// all of it lies beside the paper.
  public let aside: CGFloat
  public let sheets: [Sheet]
  /// Where the first page begins.
  public let paperTop: CGFloat
  /// The right edge of every page, which the margin is attached to.
  public let paperRight: CGFloat
  public let paperWidth: CGFloat
  /// The room that the margin has beside the paper. Nothing while it is closed or stands alone.
  public let margin: CGFloat
  /// How many pages lie side by side.
  public let columns: Int
  /// The upper and the lower edge of the row each page is in. Its own may be higher.
  private let rows: [ClosedRange<CGFloat>]
  /// The part of the desk that each page has for itself, if one is shown at a time.
  private let stops: [ClosedRange<CGFloat>]
  public let size: CGSize
  /// Where each page is among `sheets`. The margin asks for each of its notes, and there can be thousands of both.
  private let places: [Page.ID: Int]

  /// The desk to be seen over the first page, where the margin begins as well.
  static let head: CGFloat = 24
  /// The desk to be seen on both sides together when the pages are as wide as they can be.
  static let leastDesk: CGFloat = 24
  /// Between pages, in points of the page.
  static let gap: CGFloat = 16
  /// Under the last page, so that a note beside its end can be seen whole.
  static let foot: CGFloat = 40
  /// Over and under a page that has the window for itself.
  static let pagedHead = head
  static let pagedFoot = head

  /// - Parameters:
  ///   - usual: How wide the pages of this document are. One that is wider, such as a plan among letters, is shown
  ///     smaller, or it would push all the others aside. Without it, the widest page decides.
  ///   - viewport: Everything there is for the paper and the margin together.
  ///   - margin: How wide the margin is, or 0 if it is closed. Then the paper has its room.
  ///   - look: How wide the last look is while it is there. It lies where the margin does, and the paper keeps its size.
  ///   - isPaged: One page is shown at a time, and has at least the whole window for itself.
  ///   - isFitted: Each of those pages is made small enough for the window.
  ///   - pixels: How many pixels of the screen make a point.
  ///   - stands: The margin stands at the right edge also where it would fit beside the paper. While the paper comes
  ///     close to one blank after another it has one form all the way.
  public init(
    pages: [(id: Page.ID, size: CGSize)], usual: CGFloat? = nil, columns: Int = 1, zoom: CGFloat, viewport: CGSize,
    margin: CGFloat = Measure.margin, look: CGFloat = 0, isPaged: Bool = false, isFitted: Bool = false,
    pixels: CGFloat = 2, stands: Bool = false
  ) {
    func whole(_ value: CGFloat) -> CGFloat { (value * pixels).rounded() / pixels }
    self.zoom = zoom
    paperTop = Self.head
    let widest = usual ?? pages.map(\.size.width).max() ?? 612
    self.columns = max(columns, 1)
    let cell = whole(widest * zoom)
    let between = whole(Self.gap * zoom)
    paperWidth = cell * CGFloat(self.columns) + between * CGFloat(self.columns - 1)

    // The paper and the margin are centred together in what the small pages leave. When they don't fit, the margin stands
    // at the right, and the paper is scrolled in what is left.
    marginStands = margin > 0 && (stands || paperWidth + margin > viewport.width)
    let beside = max(margin, look)
    aside = beside > 0 && (marginStands || paperWidth + beside > viewport.width) ? beside : 0
    let viewport = aside > 0 ? CGSize(width: max(viewport.width - aside, 1), height: viewport.height) : viewport
    let margin = aside > 0 ? 0 : beside
    (self.viewport, self.margin) = (viewport, margin)
    let both = paperWidth + margin
    let left = max(0, ((viewport.width - both) / 2).rounded(.down))
    let right = left + paperWidth
    paperRight = right
    var top = paperTop
    var sheets: [Sheet] = []
    var rows: [ClosedRange<CGFloat>] = []
    var stops: [ClosedRange<CGFloat>] = []
    let tallest = max(viewport.height - Self.pagedHead - Self.pagedFoot, 80)
    for start in stride(from: 0, to: pages.count, by: self.columns) {
      let row = pages[start..<min(start + self.columns, pages.count)]
      let sizes = row.map { page in
        var zoom = zoom * min(widest / max(page.size.width, 1), 1)
        if isPaged, isFitted { zoom = min(zoom, tallest / max(page.size.height, 1)) }
        return CGSize(
          width: max(whole(page.size.width * zoom), 1), height: max(whole(page.size.height * zoom), 1))
      }
      let height = sizes.map(\.height).max() ?? 0
      if isPaged {
        let start = stops.last?.upperBound ?? 0
        stops.append(start...(start + max(viewport.height, height + Self.pagedHead + Self.pagedFoot)))
        top = start + whole(Self.pagedHead + max(tallest - height, 0) / 2)
      }
      for (column, (page, size)) in zip(row, sizes).enumerated() {
        // Pages beside each other meet in the middle, as in a book. A single one lies at the margin.
        let edge = right - CGFloat(self.columns - 1 - column) * (cell + between)
        let x = self.columns > 1 && column > 0 ? edge - cell : edge - size.width
        sheets.append(Sheet(id: page.id, size: page.size, frame: CGRect(origin: CGPoint(x: x, y: top), size: size)))
        rows.append(top...(top + height))
      }
      top += height + between
    }
    self.sheets = sheets
    places = Dictionary(sheets.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
    self.rows = rows
    self.stops = stops
    let end = stops.last?.upperBound ?? (rows.last?.upperBound ?? top) + Self.foot
    size = CGSize(width: max(viewport.width, both), height: max(viewport.height, end))
  }

  // MARK: Beside the paper

  /// Where the paper ends, from the left of what is seen, and the margin begins that lies beside it. Paper that goes on
  /// out of sight ends with what is seen.
  public func marginLeft(scrolled x: CGFloat) -> CGFloat {
    min(paperRight - x, viewport.width - margin)
  }

  /// The middle of the paper that can be seen, where messages belong.
  public func paperMiddle(scrolled x: CGFloat) -> CGFloat {
    let left = max(paperRight - paperWidth - x, 0)
    return ((left + marginLeft(scrolled: x)) / 2).rounded()
  }

  // MARK: One page at a time

  /// The part that the page in view has for itself. Nil if all pages lie under one another.
  func stop(at y: CGFloat) -> ClosedRange<CGFloat>? {
    stops.first { $0.upperBound > y + viewport.height / 2 } ?? stops.last
  }

  /// A place to scroll to at which a page stays in view. It is the same one if all pages lie under one another.
  func held(_ y: CGFloat, on index: Int) -> CGFloat {
    guard stops.indices.contains(index) else { return y }
    return min(max(y, stops[index].lowerBound), stops[index].upperBound - viewport.height)
  }

  /// The least that the desk can be scrolled while a page is in view and nobody turns to another one.
  func least(on index: Int) -> CGFloat { stops.indices.contains(index) ? stops[index].lowerBound : 0 }

  /// Where to scroll for the top of a page, with a little of the desk over it.
  func top(of index: Int) -> CGFloat {
    stops.isEmpty ? sheets[index].frame.minY - min(paperTop, 24) : stops[index].lowerBound
  }

  // MARK: Finding pages

  public func index(of id: Page.ID) -> Int? { places[id] }

  /// The pages that touch a band of the desk.
  public func pages(from top: CGFloat, to bottom: CGFloat) -> Range<Int> {
    let first = firstPage { rows[$0].upperBound > top }
    let end = firstPage { rows[$0].lowerBound >= bottom }
    return first..<max(first, end)
  }

  /// Rows lie one under the other, so half of them can be ruled out with each look.
  private func firstPage(where isPast: (Int) -> Bool) -> Int {
    var (low, high) = (0, sheets.count)
    while low < high {
      let middle = (low + high) / 2
      if isPast(middle) { high = middle } else { low = middle + 1 }
    }
    return low
  }

  /// The page at a height, or the nearest one. Of several in a row it is the first.
  public func nearestPage(to y: CGFloat) -> Int? {
    guard !sheets.isEmpty else { return nil }
    let index = min(firstPage { rows[$0].upperBound > y }, sheets.count - 1)
    let row = rows[index]
    let first = index / columns * columns
    if first > 0, y < row.lowerBound, y - rows[first - 1].upperBound < row.lowerBound - y {
      return (first - 1) / columns * columns
    }
    return first
  }

  /// The page at a point, or the nearest one.
  public func nearestPage(to point: CGPoint) -> Int? {
    guard let first = nearestPage(to: point.y) else { return nil }
    return (first..<min(first + columns, sheets.count)).min { a, b in
      func away(_ index: Int) -> CGFloat {
        let frame = sheets[index].frame
        return max(frame.minX - point.x, point.x - frame.maxX, 0)
      }
      return away(a) < away(b)
    }
  }

  /// The page someone reads when the desk is scrolled to a height.
  ///
  /// They read a little above the middle of the window. Near the beginning and the end of the
  /// document that place goes on to the edge of the window, so that the first page and the last one
  /// have their turn as well, however short they are.
  public func pageRead(scrolled y: CGFloat) -> Int? {
    let (height, end) = (viewport.height, size.height - viewport.height)
    guard end > 0 else { return sheets.isEmpty ? nil : 0 }
    let (above, below) = (max(y, 0), max(end - y, 0))
    let seen =
      end < height ? height * min(above / end, 1) : max(min(above, height * 0.4), height - below)
    return nearestPage(to: above + seen)
  }

  /// The height of a gap between two pages, or of the foot of the last one.
  public func gap(before index: Int) -> CGFloat {
    guard !sheets.isEmpty else { return paperTop }
    if index <= 0 { return rows[0].lowerBound }
    if index >= sheets.count { return rows[sheets.count - 1].upperBound }
    // Between two that lie side by side there is no height, and the top of the row stands for it.
    if rows[index - 1] == rows[index] { return rows[index].lowerBound }
    return (rows[index - 1].upperBound + rows[index].lowerBound) / 2
  }
}

/// How large the pages are shown.
public enum ZoomRule: Equatable, Sendable {
  /// Comfortable to read, and never wider than its room. A large window shows all of a page if that is larger still. A
  /// document has this size until somebody chooses another.
  case comfortable
  case width
  /// One page at a time.
  case page
  case fixed(CGFloat)

  /// The width of a letter-size page in the drawings.
  static let reading: CGFloat = 690
  /// Larger than this a page isn't by itself, however large the window is.
  static let largestByItself: CGFloat = 1.5
  /// What stands beside the paper never makes it smaller than this. Only a window that is too narrow for it does.
  static let leastBesideOthers: CGFloat = 0.5

  /// - Parameters:
  ///   - widest: Of all pages that lie side by side, together.
  ///   - page: The one that should be seen, or that is comfortable to read.
  ///   - margin: The room that the margin takes.
  ///   - largeMargin: How wide it is in a large window, open or not. Nil in a usual one.
  public func zoom(
    widest: CGFloat, page: CGSize, viewport: CGSize, margin: CGFloat = Measure.margin, largeMargin: CGFloat? = nil
  ) -> CGFloat {
    func fitting(beside margin: CGFloat) -> CGFloat {
      max(viewport.width - margin - DeskLayout.leastDesk, 80) / max(widest, 1)
    }
    let fit = fitting(beside: margin)
    let whole = max(viewport.height - 48, 80) / max(page.height, 1)
    let zoom =
      switch self {
      case .comfortable:
        min(
          max(fit, min(Self.leastBesideOthers, fitting(beside: 0))),
          max(
            Self.reading / max(min(page.width, 792), 1),
            // It leaves the margin its room also while that is closed, so that the page keeps its size when it opens.
            largeMargin.map { min(whole, fitting(beside: $0), Self.largestByItself) } ?? 0))
      case .width: fit
      case .page: min(fit, whole)
      case .fixed(let zoom): zoom
      }
    return min(
      max(zoom, CGFloat(ZoomScale.range.lowerBound)), CGFloat(ZoomScale.range.upperBound))
  }

  /// Whether the zoom changes with the window.
  var follows: Bool {
    if case .fixed = self { false } else { true }
  }

  /// Whether it depends on how wide the pages are, and not on which of them is read.
  var goesWithWidth: Bool { self == .comfortable || self == .width }
}
