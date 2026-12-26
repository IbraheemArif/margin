import AppKit
import IOSurface
import MarginCore
import MarginUI

/// One page on the desk: its picture, the blanks on it and its marks.
///
/// Everything in it is measured in points of the page from its top left, and one transform makes it
/// as large as the zoom says. So while someone zooms only that changes, and the pictures follow
/// until sharp ones are ready.
@MainActor
final class PageLayer {
  let id: Page.ID
  /// The sheet of paper. Its frame is the page's on the desk.
  let paper = StillLayer()
  private let content = StillLayer()
  private let rough = StillLayer()
  /// The whole page as it was seen from far away, under the pictures from close by.
  private let far = StillLayer()
  private let sharp = StillLayer()
  /// Larger pictures of the places that somebody goes close to.
  private let close = StillLayer()
  private let blanks = StillLayer()
  /// Marks that lie on the print like ink have to reach it, and a plain layer would put them all together first.
  private let marks = StillGroup()
  /// For ink that isn't a mark yet. It is measured like everything else here.
  let live = StillGroup()

  private let painter: PagePainter
  /// As it was shown last.
  private(set) var page: Page
  private var markLayers: [Mark.ID: MarkLayer] = [:]
  /// The page with the marks that are shown, and whether only a part of some is drawn.
  private var marked: (page: Page, pixels: CGFloat)?
  private var hasLargeMarks = false
  private var blankLayers: [FormBlank.ID: BlankLayer] = [:]

  private var grid: TileGrid?
  private var tiles: [TileGrid.Cell: CALayer] = [:]
  private var waiting: [TileGrid.Cell: Operation] = [:]
  /// Pictures at the size before, which stay until the new ones cover what can be seen.
  private var older: [CALayer] = []
  /// They show more than the new ones do, and the paper is still seen coming from where they were made for.
  private var olderIsFiner = false
  private var isOnTheWay = false
  private var closeGrid: TileGrid?
  private var closeTiles: [TileGrid.Cell: CALayer] = [:]
  private var closeWaiting: [TileGrid.Cell: Operation] = [:]
  /// The size of the picture from far away, once it was asked for.
  private var farGrid: TileGrid?
  private var farWaiting: Operation?

  init(_ page: Page, painter: PagePainter) {
    id = page.id
    self.page = page
    self.painter = painter
    paper.backgroundColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    paper.masksToBounds = true
    content.anchorPoint = .zero
    for layer in [rough, far, sharp, close, blanks, marks, live] { content.addSublayer(layer) }
    rough.contentsGravity = .resize
    far.contentsGravity = .resize
    paper.addSublayer(content)
  }

  var size: CGSize { page.size }

  /// Lets go of everything that is still being drawn.
  func discard() {
    for operation in waiting.values { operation.cancel() }
    waiting = [:]
    endCloseUp()
    dropFar()
    paper.removeFromSuperlayer()
  }

  // MARK: Its place

  /// - Parameters:
  ///   - seconds: Shows how the page gets to its new place.
  ///   - shift: How far the desk was scrolled at the same time.
  func place(_ sheet: DeskLayout.Sheet, moving seconds: Double? = nil, scrolledBy shift: CGSize = .zero) {
    let middle = CGPoint(x: sheet.frame.midX, y: sheet.frame.midY)
    let bounds = CGRect(origin: .zero, size: sheet.frame.size)
    if let seconds, paper.superlayer != nil {
      Glide.move(paper, to: middle, scrolledBy: shift, seconds: seconds)
    } else {
      paper.removeAnimation(forKey: "glide")
      paper.position = middle
    }
    paper.bounds = bounds
    content.bounds = CGRect(origin: .zero, size: page.size)
    content.position = .zero
    content.transform = CATransform3DMakeScale(sheet.scale.width, sheet.scale.height, 1)
  }

  // MARK: The picture

  /// Shows another sheet of paper: the same page after it was turned or made straight.
  func show(_ new: Page, rough picture: CGImage?) {
    if new.look != page.look {
      dropTiles()
      older.forEach { $0.removeFromSuperlayer() }
      older = []
      dropFar()
    }
    page = new
    if rough.contents == nil || picture != nil { rough.contents = picture }
    rough.frame = CGRect(origin: .zero, size: page.size)
    far.frame = rough.frame
  }

  var hasRough: Bool { rough.contents != nil }

  /// Asks for sharp pictures of what can be seen, and of what will be seen next.
  ///
  /// - Parameters:
  ///   - visible: In points of the page from its top left.
  ///   - ahead: The same, with what comes next. Beyond it pictures are dropped.
  ///   - kept: What is still seen on the way to somewhere else. Pictures there stay, and none are asked for.
  ///   - next: Where somebody will be next, far from what is seen now. It is drawn before they are there.
  func sharpen(
    for sheet: DeskLayout.Sheet, pixels: CGFloat, visible: CGRect, ahead: CGRect, kept: CGRect = .zero,
    next: CGRect = .zero, isUrgent: Bool
  ) {
    let wanted = TileGrid(
      width: Int((sheet.frame.width * pixels).rounded()),
      height: Int((sheet.frame.height * pixels).rounded()))
    if wanted != grid {
      // Only what is complete is worth keeping under the new pictures.
      let isComplete = waiting.isEmpty && !tiles.isEmpty
      if isComplete || older.isEmpty {
        older.forEach { $0.removeFromSuperlayer() }
        older = Array(tiles.values)
        tiles = [:]
        // On the way back from close by, the finer pictures stay over the new ones: they are what is seen.
        let isFiner = !kept.isEmpty && (grid.map { $0.pixels.width > wanted.pixels.width } ?? false)
        for layer in older { layer.zPosition = isFiner ? 1 : 0 }
        olderIsFiner = isFiner
      }
      dropTiles()
      grid = wanted
    }
    isOnTheWay = !kept.isEmpty
    guard let grid else { return }
    let scale = CGSize(
      width: CGFloat(grid.pixels.width) / page.size.width,
      height: CGFloat(grid.pixels.height) / page.size.height)
    func onGrid(_ rect: CGRect) -> CGRect {
      CGRect(
        x: rect.minX * scale.width, y: rect.minY * scale.height, width: rect.width * scale.width,
        height: rect.height * scale.height)
    }
    let near = Set(grid.cells(in: onGrid(ahead))).union(grid.cells(in: onGrid(next)))
    let seen = Set(grid.cells(in: onGrid(visible)))
    let staying = Set(grid.cells(in: onGrid(kept)))
    for (cell, layer) in tiles where !near.contains(cell) && !staying.contains(cell) {
      layer.removeFromSuperlayer()
      tiles[cell] = nil
    }
    for (cell, operation) in waiting where !near.contains(cell) {
      operation.cancel()
      waiting[cell] = nil
    }
    for cell in near where tiles[cell] == nil {
      // The page as it was seen before somebody came close is still there, and is this very picture.
      if grid == farGrid, farWaiting == nil, let picture = far.contents {
        show(picture, for: cell, of: grid, scale: scale)
        continue
      }
      if let operation = waiting[cell] {
        if isUrgent, seen.contains(cell) { operation.queuePriority = .veryHigh }
        continue
      }
      let area = grid.area(of: cell)
      let job = PagePainter.Job(
        page: page, pixels: grid.pixels, area: area, isUrgent: isUrgent && seen.contains(cell))
      waiting[cell] = painter.paint(job) { [weak self] tile in
        self?.take(tile, for: cell, of: grid, scale: scale)
      }
    }
    dropOlder(ifCovered: seen)
    self.seen = seen
  }

  private var seen: Set<TileGrid.Cell> = []

  private func take(
    _ tile: PaintedTile, for cell: TileGrid.Cell, of grid: TileGrid, scale: CGSize
  ) {
    guard grid == self.grid else { return }
    waiting[cell] = nil
    show(tile.surface, for: cell, of: grid, scale: scale)
  }

  private func show(_ picture: Any, for cell: TileGrid.Cell, of grid: TileGrid, scale: CGSize) {
    Glide.still {
      let layer = StillLayer()
      let area = grid.area(of: cell)
      layer.frame = CGRect(
        x: area.minX / scale.width, y: area.minY / scale.height, width: area.width / scale.width,
        height: area.height / scale.height)
      layer.contents = picture
      sharp.addSublayer(layer)
      tiles[cell] = layer
      dropOlder(ifCovered: seen)
    }
  }

  // MARK: From far away

  /// Keeps a picture of the whole page as it is seen from far away, while somebody is close to a part of it. On the way
  /// there and back all of the page is seen for a moment, and it is never the small picture then.
  ///
  /// - Parameter size: Of the page in pixels, as it is seen from far away.
  func keepFar(_ size: CGSize) {
    // More than one picture can hold is seen less sharp for that moment.
    let most = sqrt(CGFloat(TileGrid.wholePage) / max(size.width * size.height, 1))
    let fits = min(most * 0.99, 8190 / max(size.width, size.height, 1), 1)
    let wanted = TileGrid(width: Int((size.width * fits).rounded()), height: Int((size.height * fits).rounded()))
    guard wanted != farGrid else { return }
    dropFar()
    farGrid = wanted
    // What is shown is that picture already.
    if grid == wanted, waiting.isEmpty, tiles.count == 1, let picture = tiles.values.first?.contents {
      return Glide.still { far.contents = picture }
    }
    let job = PagePainter.Job(
      page: page, pixels: wanted.pixels, area: wanted.area(of: TileGrid.Cell(column: 0, row: 0)), isUrgent: false)
    farWaiting = painter.paint(job) { [weak self] tile in
      guard let self, farGrid == wanted else { return }
      farWaiting = nil
      Glide.still { self.far.contents = tile.surface }
    }
  }

  func dropFar() {
    guard farGrid != nil else { return }
    farWaiting?.cancel()
    (farGrid, farWaiting) = (nil, nil)
    Glide.still { far.contents = nil }
  }

  /// Whether the picture from far away is there.
  var hasFar: Bool { far.contents != nil }

  /// The page as it is shown, with its marks, if it is drawn as a whole.
  func picture() -> CGImage? {
    guard let grid, grid.columns == 1, grid.rows == 1, let tile = tiles.values.first?.contents,
      let surface = tile as? IOSurface,
      let context = CGContext(
        data: nil, width: grid.pixels.width, height: grid.pixels.height, bitsPerComponent: 8,
        bytesPerRow: surface.bytesPerRow, space: PagePainter.colours,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
          | CGBitmapInfo.byteOrder32Little.rawValue), let memory = context.data
    else { return nil }
    surface.lock(options: .readOnly, seed: nil)
    memcpy(memory, surface.baseAddress, surface.bytesPerRow * grid.pixels.height)
    surface.unlock(options: .readOnly, seed: nil)
    PagePainter.prepare(context)
    context.scaleBy(
      x: CGFloat(grid.pixels.width) / page.size.width,
      y: CGFloat(grid.pixels.height) / page.size.height)
    page.drawMarks(in: context)
    return context.makeImage()
  }

  // MARK: Close up

  /// Asks for pictures of some parts of the page as they are seen from close by, and drops the others.
  ///
  /// - Parameters:
  ///   - parts: In points of the page from its top left, the next one first.
  ///   - pixels: How many pixels one point gets there.
  func prepareCloseUp(of parts: [CGRect], pixels: CGFloat) {
    let grid = TileGrid(
      width: Int((page.size.width * pixels).rounded()), height: Int((page.size.height * pixels).rounded()))
    if grid != closeGrid { endCloseUp() }
    closeGrid = grid
    let scale = CGSize(
      width: CGFloat(grid.pixels.width) / page.size.width, height: CGFloat(grid.pixels.height) / page.size.height)
    var wanted: [TileGrid.Cell] = []
    for part in parts {
      let area = CGRect(
        x: part.minX * scale.width, y: part.minY * scale.height, width: part.width * scale.width,
        height: part.height * scale.height)
      wanted += grid.cells(in: area).filter { !wanted.contains($0) }
    }
    // What was seen last is still on the screen when the next flight begins, so a few more stay.
    for (cell, operation) in closeWaiting where !wanted.contains(cell) {
      operation.cancel()
      closeWaiting[cell] = nil
    }
    if closeTiles.count > 24 {
      for (cell, layer) in closeTiles where !wanted.contains(cell) && !isNear(cell, wanted) {
        layer.removeFromSuperlayer()
        closeTiles[cell] = nil
      }
    }
    for (number, cell) in wanted.enumerated() where closeTiles[cell] == nil && closeWaiting[cell] == nil {
      let area = grid.area(of: cell)
      let job = PagePainter.Job(page: page, pixels: grid.pixels, area: area, isUrgent: number < 6)
      closeWaiting[cell] = painter.paint(job) { [weak self] tile in
        guard let self, closeGrid == grid else { return }
        closeWaiting[cell] = nil
        Glide.still {
          let layer = StillLayer()
          layer.frame = CGRect(
            x: area.minX / scale.width, y: area.minY / scale.height, width: area.width / scale.width,
            height: area.height / scale.height)
          layer.contents = tile.surface
          self.close.addSublayer(layer)
          self.closeTiles[cell] = layer
        }
      }
    }
  }

  private func isNear(_ cell: TileGrid.Cell, _ others: [TileGrid.Cell]) -> Bool {
    others.contains { abs($0.row - cell.row) <= 2 && abs($0.column - cell.column) <= 2 }
  }

  func endCloseUp() {
    for operation in closeWaiting.values { operation.cancel() }
    closeTiles.values.forEach { $0.removeFromSuperlayer() }
    (closeGrid, closeTiles, closeWaiting) = (nil, [:], [:])
  }

  /// Whether everything that was asked for from close by is there.
  var isSharpCloseUp: Bool { closeGrid != nil && closeWaiting.isEmpty }

  private func dropOlder(ifCovered seen: Set<TileGrid.Cell>) {
    // Until the paper has landed, the finer pictures are the ones to look at.
    guard !older.isEmpty, !(olderIsFiner && isOnTheWay), seen.allSatisfy({ tiles[$0] != nil }) else { return }
    older.forEach { $0.removeFromSuperlayer() }
    older = []
  }

  private func dropTiles() {
    for operation in waiting.values { operation.cancel() }
    waiting = [:]
    tiles.values.forEach { $0.removeFromSuperlayer() }
    tiles = [:]
    grid = nil
  }

  /// Whether everything that can be seen is sharp.
  var isSharp: Bool { grid != nil && !seen.isEmpty && seen.allSatisfy { tiles[$0] != nil } }

  // MARK: Marks

  /// - Parameter moves: Shows how marks get from where they were to where they are.
  func showMarks(of page: Page, pixels: CGFloat, visible: CGRect, moves: Bool) {
    let isSame = marked.map { $0.pixels == pixels && page.hasTheSameMarks(as: $0.page) } ?? false
    self.page = page
    // Asked with every step of scrolling. Only of very large marks does it matter which part can be seen.
    if isSame, !hasLargeMarks { return }
    marked = (page, pixels)
    let shown = page.drawn
    let ids = Set(shown.map(\.id))
    for (id, old) in markLayers where !ids.contains(id) {
      markLayers[id] = nil
      if moves { Glide.fadeOut(old.layer) } else { old.layer.removeFromSuperlayer() }
    }
    // From the top left to the bottom left, the way marks are measured.
    let visible = CGRect(
      x: visible.minX, y: page.size.height - visible.maxY, width: visible.width,
      height: visible.height)
    let new = shown.filter { markLayers[$0.id] == nil }
    var made = MarkLayer.layers(of: new, on: page.size, pixels: pixels, visible: visible)[...]
    for (index, mark) in shown.enumerated() {
      if let layer = markLayers[mark.id] {
        layer.show(
          mark, on: page.size, pixels: pixels, visible: visible,
          moving: moves ? Motion.note.seconds : nil)
        layer.layer.zPosition = CGFloat(index)
        continue
      }
      let layer = made.removeFirst()
      layer.layer.zPosition = CGFloat(index)
      marks.addSublayer(layer.layer)
      markLayers[mark.id] = layer
      if moves { Glide.fadeIn(layer.layer) }
    }
    hasLargeMarks = markLayers.values.contains { !$0.isWhole }
  }

  // MARK: Blanks

  /// How strong the wash of a blank is, once it has come to rest. Nil if it has none.
  func wash(of blank: FormBlank.ID) -> Float? { blankLayers[blank]?.strength }

  func show(_ shown: [BlankLayer.Look]) {
    let ids = Set(shown.map(\.blank.id))
    for (id, layer) in blankLayers where !ids.contains(id) {
      layer.layer.removeFromSuperlayer()
      blankLayers[id] = nil
    }
    for look in shown {
      let layer = blankLayers[look.blank.id] ?? BlankLayer()
      if layer.layer.superlayer == nil { blanks.addSublayer(layer.layer) }
      blankLayers[look.blank.id] = layer
      layer.show(look, on: page.size)
    }
  }
}

extension Page {
  /// Whether all that is drawn on it is the same, and on paper of the same size. Nearly always these are the same lists,
  /// and then nothing in them is compared.
  fileprivate func hasTheSameMarks(as other: Page) -> Bool {
    size == other.size && marks == other.marks && number == other.number && watermark == other.watermark
  }
}
