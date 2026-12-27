import AppKit
import MarginCore
import MarginUI

/// The print of a page while somebody changes its size.
///
/// One picture after another is drawn of what is seen of the page, each for the size there is when it is asked for.
/// When it is done it is shown, whatever the size is by then: that is a few per cent away, and nearer than what was
/// there before. So the paper can be read all the way, and there is no moment at which it gets sharp. When the size
/// doesn't change any more, the last picture is exact by itself, and it is the same as the page has at rest.
///
/// The marks on the page are drawn together with the print, and are put in place with it.
@MainActor
final class PassingPrint {
  /// What is to be seen of the page now.
  struct Wish {
    var page: Page
    /// All of the page at the size it is seen.
    var grid: TileGrid
    /// How many pixels a point of the page gets, for its marks.
    var pixels: CGFloat
    /// In points of the page from its top left.
    var visible: CGRect
  }

  /// What the page has from before, which is drawn for one size as well.
  struct Before {
    var grid: TileGrid
    /// Whether it shows everything that is seen of the page.
    var isComplete: Bool
    /// Something coarser lies under it, where it isn't complete.
    var hidesCoarser: Bool
  }

  private struct Picture {
    let layer: CALayer
    let tile: PaintedTile
    let grid: TileGrid
    /// In points of the page from its top left.
    let area: CGRect
  }

  /// A picture that was asked for, away from the main thread.
  private struct Job: Sendable {
    let page: Page
    /// All of the page at the size it is wanted.
    let grid: TileGrid
    /// How many pixels a point of the page gets, for its marks.
    let pixels: CGFloat
    /// In points of the page from its top left, and how much more is drawn on each side, as a share of it.
    let visible: CGRect
    let reach: CGFloat
    /// The size stands still, and it gets all of these pixels.
    let isExact: Bool
    /// If it doesn't, so much of them, across.
    let share: CGFloat
    let marks: [Mark]
    let dots: Dots
  }

  private struct Drawn: Sendable {
    var tile: PaintedTile?
    /// With these many pixels it was drawn, and this part of it, in points of the page from its top left.
    var grid: TileGrid
    var area: CGRect
    var marks: [MarkLayer.Drawing]
    var dots: Dots
    /// In milliseconds.
    var time: Double
  }

  /// How fine the page itself is, if it is only a picture.
  private enum Dots: Sendable {
    case unknown
    case known(CGFloat?)
  }

  /// Holds the pictures. It lies over those from before, or under them if they are nearer to the size that is seen.
  let layer = StillLayer()
  private let painter: PagePainter
  private var wish: Wish?
  /// The hand has let go, and the desk is laid out at this size.
  private(set) var isAtRest = false
  /// The last one is what is seen. Others are only there until it has come.
  private var pictures: [Picture] = []
  private var underWay: (operation: Operation, job: Job)?
  /// What was asked for last. The same once more means that the size stands still.
  private var asked: TileGrid?
  private var changedAt: CFTimeInterval = 0
  private var isShrinking = false
  /// The picture that begins to be seen just now, over the one before.
  private weak var coming: CALayer?
  /// Looks whether the size stands still. Only needed while a finer picture is there, because otherwise the next one is
  /// on its way in any case.
  private var stillness: DispatchWorkItem?
  /// How many of the pixels that are seen the next picture gets, across. A page that takes long to draw gets fewer
  /// while its size changes, so that the next one comes sooner.
  private var share: CGFloat = 1
  private var fewerHelp = true
  /// What the last one with all of its pixels took, in milliseconds.
  private var longestAtAll = 0.0
  private var dots = Dots.unknown

  /// What the page has from before for a part of it, and the layer that holds it.
  var before: (_ visible: CGRect) -> Before? = { _ in nil }
  weak var layerBefore: CALayer?
  /// Which marks have to be drawn with the print of an area, in points of the page from its top left.
  var marks: (CGRect) -> [Mark] = { _ in [] }
  var onMarks: (_ page: Page, _ marks: [Mark], _ drawings: [MarkLayer.Drawing], _ pixels: CGFloat) -> Void = {
    _, _, _, _ in
  }
  /// There is something new to see, or what came has covered what was there.
  var onShown: () -> Void = {}

  /// No picture is wanted that would take longer than this, in milliseconds.
  private static let longest = 40.0
  /// The fewest pixels that a picture has, of those that are seen.
  private static let least: CGFloat = 0.7
  /// How many pixels a picture of a scan may have.
  private nonisolated static let mostOfScan: CGFloat = 16_000_000
  /// How long the size has to be the same until it stands still, in seconds.
  private static let still = 0.1
  /// Nobody sees the difference between two sizes that are nearer to each other.
  private static let near = 0.04
  private static let fade = 0.1

  init(painter: PagePainter) { self.painter = painter }

  /// Whether somebody changes the size, or the page doesn't have all of its pictures yet for the size it got.
  var isActive: Bool { wish != nil }

  // MARK: Asking

  /// Says what is seen of the page now. It costs next to nothing, and is said with every picture of the screen.
  ///
  /// - Parameter isAtRest: The hand has let go. What is missing then is asked for once more, and exactly.
  func follow(_ new: Wish, isAtRest: Bool = false) {
    if wish?.grid != new.grid {
      isShrinking = wish.map { new.grid.pixels.width < $0.grid.pixels.width } ?? false
      changedAt = CACurrentMediaTime()
    }
    wish = new
    self.isAtRest = isAtRest
    arrange()
    askForNext()
  }

  /// Whether a picture is good for the size that is seen, as long as that changes. A finer one is, until it is seen at
  /// half its size: then the screen would leave out some of the print. So is one that shows a scan with all of its
  /// dots.
  private func isGood(_ grid: TileGrid, for wish: Wish) -> Bool {
    let ratio = Double(grid.pixels.width) / Double(wish.grid.pixels.width)
    if ratio < 1, case .known(let dots?) = dots { return CGFloat(grid.pixels.width) > dots * wish.page.size.width - 1 }
    return ratio >= 1 && ratio <= 2
  }

  /// How far a picture is from the size that is seen. A finer one that is good for it is hardly any distance away, and
  /// a coarser one always is.
  private func distance(_ grid: TileGrid, _ wish: Wish) -> Double {
    let ratio = Double(grid.pixels.width) / Double(wish.grid.pixels.width)
    return abs(log(ratio)) * (isGood(grid, for: wish) ? 0.01 : 1)
  }

  private var standsStill: Bool { isAtRest || CACurrentMediaTime() - changedAt >= Self.still }

  private func askForNext() {
    guard underWay == nil, let wish, needsAnother(wish) else { return }
    // With the same size as last time it stands still, and there is time for all of its pixels.
    let isExact = standsStill || asked == wish.grid
    asked = wish.grid
    // More of the page comes into sight while it gets smaller.
    let reach: CGFloat = isShrinking && !isAtRest ? 0.1 : 0.02
    let around = wish.visible.insetBy(dx: -wish.visible.width * reach, dy: -wish.visible.height * reach)
    let job = Job(
      page: wish.page, grid: wish.grid, pixels: wish.pixels, visible: wish.visible, reach: reach, isExact: isExact,
      share: share, marks: marks(wish.grid.isWhole ? CGRect(origin: .zero, size: wish.page.size) : around), dots: dots)
    let operation = painter.draw(.veryHigh) {
      Self.draw(job)
    } finish: { [weak self] drawn in
      self?.take(drawn, job)
    }
    underWay = (operation, job)
  }

  private nonisolated static func draw(_ job: Job) -> Drawn {
    let start = ContinuousClock.now
    let size = job.page.size
    var dots = job.dots
    if case .unknown = dots { dots = .known(job.page.dots) }
    var grid = job.grid
    if !job.isExact {
      grid = job.grid.scaled(by: job.share)
      if case .known(let dots?) = dots { grid = scan(with: dots * size.width, for: job) }
    }
    var area = grid.whole
    if !grid.isWhole {
      let around = job.visible.insetBy(dx: -job.visible.width * job.reach, dy: -job.visible.height * job.reach)
      area = grid.onGrid(around, of: size).integral.intersection(grid.whole)
    }
    let onPage = grid.onPage(area, of: size)
    let tile = PagePainter.tile(for: PagePainter.Job(page: job.page, pixels: grid.pixels, area: area))
    let seen = CGRect(x: onPage.minX, y: size.height - onPage.maxY, width: onPage.width, height: onPage.height)
    let marks = MarkLayer.drawings(of: job.marks, on: size, pixels: job.pixels, visible: seen)
    return Drawn(
      tile: tile, grid: grid, area: onPage, marks: marks, dots: dots,
      time: (ContinuousClock.now - start) / .milliseconds(1))
  }

  /// How large a page is drawn that is only a picture. Taking such a picture out of its file takes far longer than
  /// anything else, whatever size it is drawn at. So it is drawn with all of its dots, or half or a quarter of them
  /// across, whichever is the next that is fine enough. That is good until the page is seen twice as large, or at half
  /// its size.
  private nonisolated static func scan(with dots: CGFloat, for job: Job) -> TileGrid {
    let wanted = CGFloat(job.grid.pixels.width)
    var width = dots
    while width / 2 >= wanted { width /= 2 }
    let grid = job.grid.scaled(by: width / wanted)
    // Of a very fine one that is seen as a whole this could be more than anybody has memory for.
    let area = grid.onGrid(job.visible, of: job.page.size)
    return width <= wanted || area.width * area.height <= mostOfScan ? grid : job.grid
  }

  private func needsAnother(_ wish: Wish) -> Bool {
    var there: [TileGrid] = []
    // Of what comes into sight at rest the page draws its own pictures.
    if let last = pictures.last, last.area.isAround(wish.visible) || isAtRest { there.append(last.grid) }
    if let before = before(wish.visible), before.isComplete { there.append(before.grid) }
    if there.contains(wish.grid) { return false }
    guard !isAtRest, there.contains(where: { isGood($0, for: wish) }) else { return true }
    // A scan isn't sharper than its dots are, so that is as good as an exact one until the fingers let go.
    if case .known(.some) = dots { return false }
    return standsStill || lookLater()
  }

  /// What is there is finer than needed. Once the size stands still, it is drawn as it is seen.
  private func lookLater() -> Bool {
    guard stillness == nil else { return false }
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        self?.stillness = nil
        self?.arrange()
        self?.askForNext()
      }
    }
    stillness = work
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.still, execute: work)
    return false
  }

  // MARK: Showing

  private func take(_ drawn: Drawn, _ job: Job) {
    underWay = nil
    guard let wish, wish.page.look == job.page.look else { return }
    // A page that can't be drawn like this has what it had before, and its own pictures at rest.
    guard let tile = drawn.tile else {
      end()
      return onShown()
    }
    if case .known = drawn.dots { dots = drawn.dots }
    learn(from: drawn, job)
    guard isNearer(drawn.grid, drawn.area, wish) else { return askForNext() }
    Glide.still {
      show(
        Picture(layer: Self.layer(tile.surface, on: drawn.area), tile: tile, grid: drawn.grid, area: drawn.area), wish)
      onMarks(job.page, job.marks, drawn.marks, job.pixels)
    }
    askForNext()
    onShown()
  }

  /// The next picture gets fewer pixels if this one took too long, as far as that helps. What is on some pages takes as
  /// long at any size.
  private func learn(from drawn: Drawn, _ job: Job) {
    if case .known(.some) = dots { return }
    if job.isExact || job.share == 1 { longestAtAll = drawn.time }
    if !job.isExact, job.share < 0.8, drawn.time > longestAtAll * 0.8 { fewerHelp = false }
    guard fewerHelp else { return share = 1 }
    if drawn.time > Self.longest {
      share = max(Self.least, share * CGFloat(Self.longest / drawn.time))
    } else if drawn.time < Self.longest * 0.6 {
      share = min(1, share * 1.1)
    }
  }

  /// Whether a picture that has come is better than what is seen of the page.
  private func isNearer(_ grid: TileGrid, _ area: CGRect, _ wish: Wish) -> Bool {
    guard let last = pictures.last, last.area.isAround(wish.visible) else { return true }
    return distance(grid, wish) < distance(last.grid, wish) || grid == wish.grid
  }

  private func show(_ picture: Picture, _ wish: Wish) {
    // How far what was seen until now is from this one.
    let was = pictures.last?.grid ?? before(wish.visible)?.grid
    let gap = was.map { abs(log(Double(picture.grid.pixels.width) / Double($0.pixels.width))) } ?? 0
    let older = pictures
    pictures.append(picture)
    layer.addSublayer(picture.layer)
    arrange()
    // While things move nobody sees it come. At rest it comes softly, over the old one, which stays as it is.
    guard standsStill, gap > Self.near, !Glide.reducesMotion else { return drop(older, under: picture) }
    Glide.fadeIn(picture.layer, seconds: Self.fade)
    coming = picture.layer
    // Counted here and not by the screen, which can be off or asleep.
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.fade) { [weak self] in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.drop(older, under: picture)
        guard self.coming === picture.layer else { return }
        self.coming = nil
        self.onShown()
      }
    }
  }

  /// If the new one doesn't show all that is seen of the page, because the fingers turned round while it was drawn, the
  /// last one that does stays under it. Without that the edges would be blurred for a moment.
  private func drop(_ older: [Picture], under new: Picture) {
    let stays = wish.flatMap { wish in
      new.area.isAround(wish.visible) ? nil : older.last { $0.area.isAround(wish.visible) }
    }
    let gone = older.filter { $0.layer !== stays?.layer }
    for picture in gone { picture.layer.removeFromSuperlayer() }
    pictures.removeAll { picture in gone.contains { $0.layer === picture.layer } }
  }

  /// Puts the pictures over what the page has from before, or under it if somebody has turned round and that is nearer
  /// now.
  private func arrange() {
    guard let wish, let last = pictures.last, let layerBefore, let parent = layer.superlayer,
      let layers = parent.sublayers, let place = layers.firstIndex(of: layer),
      let other = layers.firstIndex(of: layerBefore)
    else { return }
    var isUnder = false
    if let before = before(wish.visible), before.isComplete || !before.hidesCoarser {
      isUnder = distance(before.grid, wish) < distance(last.grid, wish)
    }
    guard isUnder != (place < other) else { return }
    Glide.still {
      if isUnder {
        parent.insertSublayer(layer, below: layerBefore)
      } else {
        parent.insertSublayer(layer, above: layerBefore)
      }
    }
  }

  /// A picture on a page. Those that lie beside each other must not have soft edges, or the paper would shine through
  /// between them at sizes at which they don't end on whole pixels.
  static func layer(_ picture: Any, on area: CGRect) -> CALayer {
    let layer = StillLayer()
    layer.frame = area
    layer.contents = picture
    layer.edgeAntialiasingMask = []
    return layer
  }

  // MARK: At rest

  /// Whether what is seen of the page was drawn for the size it is seen at.
  var isSharp: Bool {
    guard let wish else { return false }
    if let last = pictures.last, last.grid == wish.grid { return last.area.isAround(wish.visible) }
    return before(wish.visible).map { $0.isComplete && $0.grid == wish.grid } ?? false
  }

  /// The exact picture is on its way or has begun to be seen, and the page waits for that before it does anything else.
  var isComing: Bool { isAtRest && (underWay != nil || coming != nil) }

  /// The page as a whole, if that is what was drawn last. At rest a page of that size has this very picture.
  func whole(_ grid: TileGrid) -> PaintedTile? {
    pictures.last.flatMap { $0.grid == grid && grid.isWhole ? $0.tile : nil }
  }

  /// Whether a mark is being drawn right now for a size.
  func brings(_ mark: Mark, _ pixels: CGFloat) -> Bool {
    underWay.map { $0.job.pixels == pixels && $0.job.marks.contains(mark) } ?? false
  }

  /// The pictures are needed on a way that somebody else leads. They are handed over with the size they were drawn for.
  func handOver() -> [(layer: CALayer, grid: TileGrid)] {
    let all = pictures.map { (layer: $0.layer, grid: $0.grid) }
    pictures = []
    end()
    return all
  }

  /// The paper is another one: it was turned, or made straight.
  func pageIsOther() {
    end()
    (dots, share, fewerHelp) = (.unknown, 1, true)
  }

  func end() {
    underWay?.operation.cancel()
    stillness?.cancel()
    for picture in pictures { picture.layer.removeFromSuperlayer() }
    (underWay, stillness, wish, asked, pictures) = (nil, nil, nil, nil, [])
    (isAtRest, coming) = (false, nil)
  }
}

extension CGRect {
  /// Whether all of another one lies in it, but for what is lost by counting.
  fileprivate func isAround(_ other: CGRect) -> Bool { insetBy(dx: -0.01, dy: -0.01).contains(other) }
}
