import CoreGraphics
import MarginCore
import MarginUI

/// Where each page lies among all pages at a glance. Like the strip it is arithmetic, so that only the pages near what is
/// seen have to exist, however many there are.
struct GridLayout {
  static let rowGap: CGFloat = 28
  /// Between a page and its number, and the number itself.
  static let overNumber: CGFloat = 8
  static let number: CGFloat = 15

  let columns: Int
  let height: CGFloat
  private let frames: [CGRect]
  /// The upper and the lower edge of every row.
  private let rows: [(top: CGFloat, bottom: CGFloat)]

  /// - Parameters:
  ///   - shapes: Height divided by width, of every page.
  ///   - widths: How wide a page is at least, and at most.
  init(_ shapes: [CGFloat], width: CGFloat, widths: ClosedRange<CGFloat>, gap: CGFloat) {
    columns = max(Int((width + gap) / (widths.lowerBound + gap)), 1)
    // Nothing is known of the window yet.
    guard width > 0 else {
      (height, frames, rows) = (0, [], [])
      return
    }
    let cell = min((width - gap * CGFloat(columns - 1)) / CGFloat(columns), widths.upperBound)
    let left = (width - cell * CGFloat(columns) - gap * CGFloat(columns - 1)) / 2
    var frames: [CGRect] = []
    var rows: [(top: CGFloat, bottom: CGFloat)] = []
    frames.reserveCapacity(shapes.count)
    var top: CGFloat = 0
    for start in stride(from: 0, to: shapes.count, by: columns) {
      let heights = shapes[start..<min(start + columns, shapes.count)].map {
        cell * $0 + Self.overNumber + Self.number
      }
      let row = heights.max() ?? 0
      for (column, height) in heights.enumerated() {
        frames.append(
          CGRect(x: left + CGFloat(column) * (cell + gap), y: top + (row - height) / 2, width: cell, height: height))
      }
      rows.append((top, top + row))
      top += row + Self.rowGap
    }
    (self.frames, self.rows, height) = (frames, rows, max(top - Self.rowGap, 0))
  }

  func frame(_ index: Int) -> CGRect? { frames.indices.contains(index) ? frames[index] : nil }

  /// The pages in the rows that lie between two heights, and in one more row on both sides.
  func pages(from top: CGFloat, to bottom: CGFloat) -> Range<Int> {
    let first = max(row { $0.bottom > top } - 1, 0)
    let last = min(row { $0.top >= bottom } + 1, rows.count)
    return min(first * columns, frames.count)..<min(max(last, first) * columns, frames.count)
  }

  /// Half of the rows can be ruled out with each look.
  private func row(where isPast: ((top: CGFloat, bottom: CGFloat)) -> Bool) -> Int {
    var (low, high) = (0, rows.count)
    while low < high {
      let middle = (low + high) / 2
      if isPast(rows[middle]) { high = middle } else { low = middle + 1 }
    }
    return low
  }
}

/// Keeps what was worked out, until the pages or the window are others.
@MainActor
final class GridPlaces {
  private var known: (pages: [Page], width: CGFloat, widths: ClosedRange<CGFloat>, layout: GridLayout)?

  func layout(of pages: [Page], width: CGFloat, widths: ClosedRange<CGFloat>) -> GridLayout {
    if let known, known.width == width, known.widths == widths, Self.isSame(known.pages, pages) { return known.layout }
    let layout = GridLayout(pages.map(GridPage.shape), width: width, widths: widths, gap: GridPart.gap)
    known = (pages, width, widths, layout)
    return layout
  }

  /// Whether it is the very same array. It is kept here, so nothing else can lie in its place, and nobody has to go through
  /// thousands of pages to see it.
  private static func isSame(_ a: [Page], _ b: [Page]) -> Bool {
    a.count == b.count
      && a.withUnsafeBufferPointer { a in b.withUnsafeBufferPointer { a.baseAddress == $0.baseAddress } }
  }
}
