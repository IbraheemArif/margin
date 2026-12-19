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
  /// What can be seen at once: everything right of the small pages and under the bar.
  public let viewport: CGSize
  public let sheets: [Sheet]
  /// Where the first page begins.
  public let paperTop: CGFloat
  /// The right edge of every page, which the margin is attached to.
  public let paperRight: CGFloat
  public let paperWidth: CGFloat
  public let size: CGSize

  /// The desk to be seen beside the paper, if there is any room at all.
  static let leastDesk: CGFloat = 24
  /// Between pages, in points of the page.
  static let gap: CGFloat = 16
  /// Under the last page, so that the tray never has to cover its foot.
  static let foot: CGFloat = 112

  /// - Parameters:
  ///   - usual: How wide the pages of this document are. One that is wider, such as a plan among letters, is shown
  ///     smaller, or it would push all the others under the margin. Without it, the widest page decides.
  ///   - pixels: How many pixels of the screen make a point.
  public init(
    pages: [(id: Page.ID, size: CGSize)], usual: CGFloat? = nil, zoom: CGFloat, viewport: CGSize, pixels: CGFloat = 2
  ) {
    func whole(_ value: CGFloat) -> CGFloat { (value * pixels).rounded() / pixels }
    self.zoom = zoom
    self.viewport = viewport
    paperTop = Self.paperTop(for: viewport.height)
    let widest = usual ?? pages.map(\.size.width).max() ?? 612
    paperWidth = whole(widest * zoom)

    // The paper and the margin are centred together in what the small pages leave. When they don't
    // fit, the paper goes under the margin and is scrolled.
    let both = paperWidth + Measure.margin
    let free = viewport.width - both
    // In a small window all that is left goes between the small pages and the paper, where it is
    // needed, and the margin ends with the window.
    let left = max(0, max(free / 2, min(free, Self.leastDesk)).rounded(.down))
    let right = left + paperWidth
    paperRight = right
    var top = paperTop
    sheets = pages.map { page in
      let zoom = zoom * min(widest / max(page.size.width, 1), 1)
      let size = CGSize(
        width: max(whole(page.size.width * zoom), 1), height: max(whole(page.size.height * zoom), 1)
      )
      defer { top += size.height + whole(Self.gap * zoom) }
      return Sheet(
        id: page.id, size: page.size,
        frame: CGRect(
          x: right - size.width, y: top, width: size.width, height: size.height))
    }
    let end = (sheets.last?.frame.maxY ?? top) + Self.foot
    size = CGSize(width: max(viewport.width, both), height: max(viewport.height, end))
  }

  /// More of the desk is seen over the first page where there is room for it.
  static func paperTop(for height: CGFloat) -> CGFloat {
    let room = min(max((height - 548) / 300, 0), 1)
    return (24 + 44 * room).rounded()
  }

  // MARK: Beside the paper

  /// Where the margin begins, from the left of what is seen. It follows the paper, but not out of
  /// the window.
  public func marginLeft(scrolled x: CGFloat) -> CGFloat {
    min(paperRight - x, viewport.width - Measure.margin)
  }

  /// The middle of the paper that can be seen, where the tray belongs.
  public func paperMiddle(scrolled x: CGFloat) -> CGFloat {
    let left = max(paperRight - paperWidth - x, 0)
    return ((left + marginLeft(scrolled: x)) / 2).rounded()
  }

  // MARK: Finding pages

  public func index(of id: Page.ID) -> Int? { sheets.firstIndex { $0.id == id } }

  /// The pages that touch a band of the desk.
  public func pages(from top: CGFloat, to bottom: CGFloat) -> Range<Int> {
    let first = firstPage { $0.frame.maxY > top }
    let end = firstPage { $0.frame.minY >= bottom }
    return first..<max(first, end)
  }

  /// Pages lie one under the other, so half of them can be ruled out with each look.
  private func firstPage(where isPast: (Sheet) -> Bool) -> Int {
    var (low, high) = (0, sheets.count)
    while low < high {
      let middle = (low + high) / 2
      if isPast(sheets[middle]) { high = middle } else { low = middle + 1 }
    }
    return low
  }

  /// The page at a height, or the nearest one.
  public func nearestPage(to y: CGFloat) -> Int? {
    guard !sheets.isEmpty else { return nil }
    let index = min(firstPage { $0.frame.maxY > y }, sheets.count - 1)
    let frame = sheets[index].frame
    if index > 0, y < frame.minY, y - sheets[index - 1].frame.maxY < frame.minY - y {
      return index - 1
    }
    return index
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
    if index <= 0 { return sheets[0].frame.minY }
    if index >= sheets.count { return sheets[sheets.count - 1].frame.maxY }
    return (sheets[index - 1].frame.maxY + sheets[index].frame.minY) / 2
  }
}

/// How large the pages are shown.
public enum ZoomRule: Equatable, Sendable {
  /// Comfortable to read, and never wider than the window. A document is opened like this, and then
  /// keeps its size.
  case opening
  case width
  /// One page at a time.
  case page
  case fixed(CGFloat)

  /// The width of a letter-size page in the drawings.
  static let comfortable: CGFloat = 690

  public func zoom(widest: CGFloat, page: CGSize, viewport: CGSize) -> CGFloat {
    let room = max(viewport.width - Measure.margin - 24, 80)
    let fit = room / max(widest, 1)
    let zoom =
      switch self {
      case .opening: min(fit, Self.comfortable / max(min(widest, 792), 1))
      case .width: fit
      case .page: min(fit, max(viewport.height - 48, 80) / max(page.height, 1))
      case .fixed(let zoom): zoom
      }
    return min(
      max(zoom, CGFloat(ZoomScale.range.lowerBound)), CGFloat(ZoomScale.range.upperBound))
  }

  /// Whether the zoom changes with the window.
  var follows: Bool {
    if case .fixed = self { false } else { true }
  }
}
