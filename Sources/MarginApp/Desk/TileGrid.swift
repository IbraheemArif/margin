import CoreGraphics

/// How a page is cut into pictures at one size.
///
/// A page that isn't much larger than the window is one picture, because drawing it costs as much
/// for a part as for the whole. Only when it is magnified is it cut up, so that what can't be seen
/// isn't drawn.
struct TileGrid: Equatable {
  struct Cell: Hashable {
    let column: Int
    let row: Int
  }

  let pixels: (width: Int, height: Int)
  private let side: (width: Int, height: Int)
  let columns: Int
  let rows: Int

  static let wholePage = 7_000_000
  static let cut = 1024

  init(width: Int, height: Int) {
    pixels = (max(width, 1), max(height, 1))
    let isWhole = pixels.width * pixels.height <= Self.wholePage && max(width, height) <= 8192
    side = isWhole ? pixels : (Self.cut, Self.cut)
    columns = (pixels.width + side.width - 1) / side.width
    rows = (pixels.height + side.height - 1) / side.height
  }

  static func == (a: TileGrid, b: TileGrid) -> Bool { a.pixels == b.pixels }

  /// In pixels from the top left of the page.
  func area(of cell: Cell) -> CGRect {
    let (x, y) = (cell.column * side.width, cell.row * side.height)
    return CGRect(
      x: x, y: y, width: min(side.width, pixels.width - x),
      height: min(side.height, pixels.height - y))
  }

  /// The cells that touch an area, in pixels from the top left.
  func cells(in area: CGRect) -> [Cell] {
    let area = area.intersection(CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height))
    guard !area.isNull, area.width > 0, area.height > 0 else { return [] }
    let columns = Int(area.minX) / side.width...(Int(area.maxX.rounded(.up)) - 1) / side.width
    let rows = Int(area.minY) / side.height...(Int(area.maxY.rounded(.up)) - 1) / side.height
    return rows.flatMap { row in columns.map { Cell(column: $0, row: row) } }
  }
}
