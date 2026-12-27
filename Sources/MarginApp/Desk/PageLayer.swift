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
  /// What is drawn while somebody changes the size. It lies over or under the pictures from before.
  private let passing: PassingPrint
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
  /// Pictures at the sizes before, which stay until the new ones cover what can be seen. The first of them were
  /// complete.
  private var older: [Older] = []
  /// They show more than the new ones do, and the paper is still seen coming from where they were made for.
  private var olderIsFiner = false
  private var isOnTheWay = false
  /// The squares that are wanted, and how much they matter.
  private var near: Set<TileGrid.Cell> = []
  private var isUrgent = false
  /// Marks that are drawn for another size, away from the main thread.
  private var lateMarks: (operation: Operation, marks: [Mark], pixels: CGFloat)?
  private var closeGrid: TileGrid?
  private var closeTiles: [TileGrid.Cell: CALayer] = [:]
  private var closeWaiting: [TileGrid.Cell: Operation] = [:]
  /// The size of the picture from far away, once it was asked for.
  private var farGrid: TileGrid?
  private var farWaiting: Operation?

  /// The pictures of one size that isn't wanted any more, as far as they had come.
  private struct Older {
    var grid: TileGrid
    var layers: [CALayer]
    /// None if it is what was drawn on the way, which isn't cut up.
    var cells: Set<TileGrid.Cell> = []

    func shows(_ area: CGRect, of page: CGSize) -> Bool {
      grid.cells(in: grid.onGrid(area, of: page)).allSatisfy(cells.contains)
    }
  }

  init(_ page: Page, painter: PagePainter) {
    id = page.id
    self.page = page
    self.painter = painter
    passing = PassingPrint(painter: painter)
    paper.backgroundColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    paper.masksToBounds = true
    content.anchorPoint = .zero
    for layer in [rough, far, sharp, passing.layer, close, blanks, marks, live] { content.addSublayer(layer) }
    rough.contentsGravity = .resize
    far.contentsGravity = .resize
    paper.addSublayer(content)
    passing.layerBefore = sharp
    passing.before = { [weak self] in self?.before(for: $0) }
    passing.marks = { [weak self] in self?.marksToDraw(in: $0) ?? [] }
    passing.onMarks = { [weak self] in self?.take($2, of: $1, on: $0, pixels: $3) }
    passing.onShown = { [weak self] in self?.printHasCome() }
  }

  var size: CGSize { page.size }

  /// Lets go of everything that is still being drawn.
  func discard() {
    for operation in waiting.values { operation.cancel() }
    waiting = [:]
    lateMarks?.operation.cancel()
    passing.end()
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
    paper.transform = CATransform3DIdentity
    content.bounds = CGRect(origin: .zero, size: page.size)
    content.position = .zero
    content.transform = CATransform3DMakeScale(sheet.scale.width, sheet.scale.height, 1)
  }

  /// Makes the page what it will be once the desk is laid out at the size that is seen, on a desk that still lies as
  /// before.
  ///
  /// A page is as large as whole pixels allow. If the one that was laid out were only enlarged, it would be off by a
  /// part of a pixel, or by a whole one at its foot, and print that was drawn for the size that is seen would be
  /// blurred by that. And dark paper is a filter: the Mac gives it as many pixels as it takes for the size that the
  /// paper was laid out at, and from about 1.2 times that size on only half as many.
  ///
  /// - Parameters:
  ///   - sheet: As the page will lie.
  ///   - frame: Where that is on the desk as it is laid out now.
  func fit(_ sheet: DeskLayout.Sheet, in frame: CGRect) {
    paper.bounds = CGRect(origin: .zero, size: sheet.frame.size)
    paper.position = CGPoint(x: frame.midX, y: frame.midY)
    paper.transform = CATransform3DMakeScale(
      frame.width / sheet.frame.width, frame.height / sheet.frame.height, 1)
    content.bounds = CGRect(origin: .zero, size: page.size)
    content.position = .zero
    content.transform = CATransform3DMakeScale(sheet.scale.width, sheet.scale.height, 1)
  }

  // MARK: The picture

  /// Shows another sheet of paper: the same page after it was turned or made straight.
  func show(_ new: Page, rough picture: CGImage?) {
    if new.look != page.look {
      dropTiles()
      forgetOlder()
      passing.pageIsOther()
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
    let wanted = TileGrid(sheet, pixels: pixels)
    // Somebody has changed the size with their fingers, and now the paper flies on from there.
    if !kept.isEmpty, passing.isActive { takeOverPassing() }
    if wanted != grid {
      makeOlder(isOnTheWay: !kept.isEmpty, wanted: wanted)
      grid = wanted
    }
    isOnTheWay = !kept.isEmpty
    guard let grid else { return }
    func cells(_ area: CGRect) -> Set<TileGrid.Cell> { Set(grid.cells(in: grid.onGrid(area, of: page.size))) }
    near = cells(ahead).union(cells(next))
    self.isUrgent = isUrgent
    seen = cells(visible)
    let staying = cells(kept)
    for (cell, layer) in tiles where !near.contains(cell) && !staying.contains(cell) {
      layer.removeFromSuperlayer()
      tiles[cell] = nil
    }
    for (cell, operation) in waiting where !near.contains(cell) {
      operation.cancel()
      waiting[cell] = nil
    }
    if passing.isActive {
      if visible.isEmpty {
        passing.end()
      } else {
        passing.follow(
          PassingPrint.Wish(page: page, grid: wanted, pixels: pixels * sheet.scale.width, visible: visible),
          isAtRest: true)
      }
    }
    askForTiles()
    dropOlder()
  }

  /// Asks for the squares that aren't there yet.
  private func askForTiles() {
    // While the size changes nobody will see them. After that, one picture of what is seen comes first. A square costs
    // as much as that, and there are a dozen of them.
    guard let grid, !passing.isActive || passing.isAtRest, !passing.isComing else { return }
    if let whole = passing.whole(grid), tiles.isEmpty {
      show(whole.surface, for: TileGrid.Cell(column: 0, row: 0), of: grid)
    }
    for cell in near where tiles[cell] == nil {
      // The page as it was seen before somebody came close is still there, and is this very picture.
      if grid == farGrid, farWaiting == nil, let picture = far.contents {
        show(picture, for: cell, of: grid)
        continue
      }
      let isUrgent = isUrgent && seen.contains(cell) && !passing.isActive
      if let operation = waiting[cell] {
        if isUrgent { operation.queuePriority = .veryHigh }
        continue
      }
      let job = PagePainter.Job(page: page, pixels: grid.pixels, area: grid.area(of: cell), isUrgent: isUrgent)
      waiting[cell] = painter.paint(job) { [weak self] tile in self?.take(tile, for: cell, of: grid) }
    }
  }

  private var seen: Set<TileGrid.Cell> = []

  private func take(_ tile: PaintedTile, for cell: TileGrid.Cell, of grid: TileGrid) {
    guard grid == self.grid else { return }
    waiting[cell] = nil
    show(tile.surface, for: cell, of: grid)
  }

  private func show(_ picture: Any, for cell: TileGrid.Cell, of grid: TileGrid) {
    Glide.still {
      let layer = PassingPrint.layer(picture, on: grid.onPage(grid.area(of: cell), of: page.size))
      sharp.addSublayer(layer)
      tiles[cell] = layer
      dropOlder()
    }
  }

  // MARK: While the size changes

  /// Follows somebody's fingers with the print. It costs next to nothing if there is nothing to do.
  ///
  /// - Parameters:
  ///   - sheet: As the page would be laid out at the size that is seen.
  ///   - visible: What is seen of it then, in points of the page from its top left.
  func follow(_ page: Page, _ sheet: DeskLayout.Sheet, pixels: CGFloat, visible: CGRect) {
    let wanted = TileGrid(sheet, pixels: pixels)
    // What hasn't been begun at the size before would only keep the others waiting.
    if wanted != grid {
      for (cell, operation) in waiting where !operation.isExecuting {
        operation.cancel()
        waiting[cell] = nil
      }
      // The marks come with the print from now on. Those of the size before would only come after them.
      lateMarks?.operation.cancel()
      lateMarks = nil
    }
    passing.follow(PassingPrint.Wish(page: page, grid: wanted, pixels: pixels * sheet.scale.width, visible: visible))
  }

  /// What there is from before for a part of the page, in points from its top left. Where the newest pictures don't
  /// show all of it, those under them are seen as well, and they are the ones that count.
  private func before(for visible: CGRect) -> PassingPrint.Before? {
    var all = older
    if let grid, !tiles.isEmpty {
      all.append(Older(grid: grid, layers: [], cells: Set(tiles.keys)))
    }
    if let shown = all.last(where: { $0.shows(visible, of: page.size) }) {
      return .init(grid: shown.grid, isComplete: true, hidesCoarser: false)
    }
    return all.last.map { .init(grid: $0.grid, isComplete: false, hidesCoarser: all.count > 1) }
  }

  private func printHasCome() {
    askForTiles()
    dropOlder()
  }

  /// What was drawn on the way counts as the pictures of the size before.
  private func takeOverPassing() {
    let pictures = passing.handOver()
    guard let last = pictures.last else { return }
    Glide.still {
      for picture in pictures { sharp.addSublayer(picture.layer) }
      makeOlder(isOnTheWay: false, wanted: nil)
      older.append(Older(grid: last.grid, layers: pictures.map(\.layer)))
    }
  }

  // MARK: The size before

  /// What is shown now stays under the pictures of another size, until those cover what is seen.
  private func makeOlder(isOnTheWay: Bool, wanted: TileGrid?) {
    let isComplete = !tiles.isEmpty && seen.allSatisfy { tiles[$0] != nil }
    if isComplete { forgetOlder() }
    if let grid, !tiles.isEmpty {
      older.append(Older(grid: grid, layers: Array(tiles.values), cells: Set(tiles.keys)))
      tiles = [:]
    }
    // Squares that had come stay as well, although some were missing: without them the page would get blurred again. Of
    // several sizes one after the other the complete one and the last two are enough.
    if older.count > 3 { older.remove(at: 1).layers.forEach { $0.removeFromSuperlayer() } }
    dropTiles()
    guard let wanted else { return }
    // On the way back from close by, the finer pictures stay over the new ones: they are what is seen.
    func isFiner(_ old: Older) -> Bool { isOnTheWay && old.grid.pixels.width > wanted.pixels.width }
    olderIsFiner = older.contains(where: isFiner)
    for old in older {
      for layer in old.layers { layer.zPosition = isFiner(old) ? 1 : 0 }
    }
  }

  private func forgetOlder() {
    older.forEach { $0.layers.forEach { $0.removeFromSuperlayer() } }
    older = []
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
          let layer = PassingPrint.layer(tile.surface, on: grid.onPage(area, of: self.page.size))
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

  /// The pictures from before go once the new ones cover what is seen.
  private func dropOlder() {
    // Until the paper has landed, the finer pictures are the ones to look at.
    guard !(olderIsFiner && isOnTheWay), seen.allSatisfy({ tiles[$0] != nil }) else { return }
    forgetOlder()
    // What was drawn on the way is the same as they are, if it is there to the end.
    if passing.isActive, passing.isAtRest, !passing.isComing { passing.end() }
  }

  private func dropTiles() {
    for operation in waiting.values { operation.cancel() }
    waiting = [:]
    tiles.values.forEach { $0.removeFromSuperlayer() }
    tiles = [:]
    grid = nil
  }

  /// Whether everything that can be seen is as sharp as it gets, also while its size changes.
  var isSharp: Bool {
    if passing.isActive { return passing.isSharp && lateMarks == nil }
    return grid != nil && !seen.isEmpty && seen.allSatisfy { tiles[$0] != nil } && lateMarks == nil
  }

  // MARK: Marks

  /// - Parameter moves: Shows how marks get from where they were to where they are.
  func showMarks(of page: Page, pixels: CGFloat, visible: CGRect, moves: Bool) {
    let isSame = marked.map { $0.pixels == pixels && page.hasTheSameMarks(as: $0.page) } ?? false
    self.page = page
    // Asked with every step of scrolling. Only of very large marks does it matter which part can be seen.
    if isSame, !hasLargeMarks { return }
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
    // Those that are only seen at another size are drawn away from the main thread. A page can have hundreds of
    // answers.
    var late: [Mark] = []
    for (index, mark) in shown.enumerated() {
      if let layer = markLayers[mark.id] {
        layer.layer.zPosition = CGFloat(index)
        if layer.isOnlyAtAnotherSize(mark, on: page.size, pixels: pixels, visible: visible) {
          late.append(mark)
        } else {
          layer.show(
            mark, on: page.size, pixels: pixels, visible: visible,
            moving: moves ? Motion.note.seconds : nil)
        }
        continue
      }
      let layer = made.removeFirst()
      layer.layer.zPosition = CGFloat(index)
      marks.addSublayer(layer.layer)
      markLayers[mark.id] = layer
      if moves { Glide.fadeIn(layer.layer) }
    }
    hasLargeMarks = markLayers.values.contains { !$0.isWhole }
    marked = late.isEmpty ? (page, pixels) : nil
    draw(late, pixels: pixels, visible: visible)
  }

  /// A page that comes into sight while things move gets its print and its marks a moment later. What covers words is
  /// there from the first moment, because the small picture under it shows them.
  func coverWords(pixels: CGFloat) {
    let covers = page.drawn.enumerated().filter { $0.element.cover != nil && markLayers[$0.element.id] == nil }
    guard !covers.isEmpty else { return }
    let made = MarkLayer.layers(
      of: covers.map(\.element), on: page.size, pixels: pixels, visible: CGRect(origin: .zero, size: page.size))
    for (layer, index) in zip(made, covers.map(\.offset)) {
      layer.layer.zPosition = CGFloat(index)
      marks.addSublayer(layer.layer)
      markLayers[layer.mark.id] = layer
    }
    hasLargeMarks = markLayers.values.contains { !$0.isWhole }
    marked = nil
  }

  private func draw(_ late: [Mark], pixels: CGFloat, visible: CGRect) {
    // Some of them come with the print.
    let late = late.filter { !passing.brings($0, pixels) }
    if let lateMarks {
      if lateMarks.pixels == pixels, !late.isEmpty, late.allSatisfy(lateMarks.marks.contains) { return }
      lateMarks.operation.cancel()
      self.lateMarks = nil
    }
    guard !late.isEmpty else { return }
    let (page, size) = (page, page.size)
    let operation = painter.draw(.high) {
      MarkLayer.drawings(of: late, on: size, pixels: pixels, visible: visible)
    } finish: { [weak self] drawings in
      guard let self else { return }
      lateMarks = nil
      Glide.still { self.take(drawings, of: late, on: page, pixels: pixels) }
    }
    lateMarks = (operation, late, pixels)
  }

  /// Those that touch a part of the page, in points from its top left, and all that were never drawn.
  private func marksToDraw(in area: CGRect) -> [Mark] {
    let area = CGRect(x: area.minX, y: page.size.height - area.maxY, width: area.width, height: area.height)
    return page.drawn.filter { markLayers[$0.id] == nil || $0.frame.intersects(area) }
  }

  /// Takes marks that were drawn away from the main thread. If somebody has changed one meanwhile, it stays as it is
  /// now.
  private func take(_ drawings: [MarkLayer.Drawing], of drawn: [Mark], on old: Page, pixels: CGFloat) {
    let shown = page.drawn
    let isSame = page.hasTheSameMarks(as: old)
    for (mark, drawing) in zip(drawn, drawings) {
      if let layer = markLayers[mark.id] {
        if layer.mark == mark { layer.take(drawing, on: page.size, pixels: pixels) }
      } else if isSame, let index = shown.firstIndex(where: { $0.id == mark.id }) {
        let layer = MarkLayer(mark)
        layer.take(drawing, on: page.size, pixels: pixels)
        layer.layer.zPosition = CGFloat(index)
        marks.addSublayer(layer.layer)
        markLayers[mark.id] = layer
      }
    }
    hasLargeMarks = markLayers.values.contains { !$0.isWhole }
    let isAll = isSame && markLayers.count == shown.count && markLayers.values.allSatisfy { $0.isDrawn(for: pixels) }
    marked = isAll ? (page, pixels) : nil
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
