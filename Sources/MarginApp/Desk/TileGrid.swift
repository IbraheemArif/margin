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

  /// For a page at the size it has on the desk.
  init(_ sheet: DeskLayout.Sheet, pixels: CGFloat) {
    self.init(
      width: Int((sheet.frame.width * pixels).rounded()), height: Int((sheet.frame.height * pixels).rounded()))
  }

  static func == (a: TileGrid, b: TileGrid) -> Bool { a.pixels == b.pixels }

  /// Whether the page is one picture.
  var isWhole: Bool { columns == 1 && rows == 1 }
  var whole: CGRect { CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height) }

  /// The same page with fewer or more pixels.
  func scaled(by share: CGFloat) -> TileGrid {
    guard share != 1 else { return self }
    return TileGrid(
      width: Int((CGFloat(pixels.width) * share).rounded()), height: Int((CGFloat(pixels.height) * share).rounded()))
  }

  /// How many pixels a point of the page gets.
  func scale(of page: CGSize) -> CGSize {
    CGSize(width: CGFloat(pixels.width) / page.width, height: CGFloat(pixels.height) / page.height)
  }

  /// From points of the page to pixels, both from its top left.
  func onGrid(_ area: CGRect, of page: CGSize) -> CGRect {
    let scale = scale(of: page)
    return CGRect(
      x: area.minX * scale.width, y: area.minY * scale.height, width: area.width * scale.width,
      height: area.height * scale.height)
  }

  /// The way back.
  func onPage(_ area: CGRect, of page: CGSize) -> CGRect {
    let scale = scale(of: page)
    return CGRect(
      x: area.minX / scale.width, y: area.minY / scale.height, width: area.width / scale.width,
      height: area.height / scale.height)
  }

  /// In pixels from the top left of the page.
  func area(of cell: Cell) -> CGRect {
    let (x, y) = (cell.column * side.width, cell.row * side.height)
    return CGRect(
      x: x, y: y, width: min(side.width, pixels.width - x),
      height: min(side.height, pixels.height - y))
  }

  /// The cells that touch an area, in pixels from the top left.
  func cells(in area: CGRect) -> [Cell] {
    let area = area.intersection(whole)
    guard !area.isNull, area.width > 0, area.height > 0 else { return [] }
    let columns = Int(area.minX) / side.width...(Int(area.maxX.rounded(.up)) - 1) / side.width
    let rows = Int(area.minY) / side.height...(Int(area.maxY.rounded(.up)) - 1) / side.height
    return rows.flatMap { row in columns.map { Cell(column: $0, row: row) } }
  }
}
