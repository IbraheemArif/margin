import AppKit
import MarginCore
import MarginUI
import Observation
import SwiftUI

/// The small pictures of pages: for the pages at the left, for all of them at a glance, and for a page on the desk until
/// its sharp one is ready.
///
/// Memory follows what is seen. The pages in view are drawn first and then a few screens around them, the nearest first.
/// What was scrolled past isn't drawn any more, and its picture is given back. A tiny one of it stays, which is shown at
/// once when somebody comes back.
@MainActor
public final class PagePictures {
  /// Where small pages are seen.
  enum Place: Hashable { case desk, strip, grid }

  /// What can be seen in one place.
  private struct Sight: Equatable {
    /// Nil if the pages lie there as they do in the document.
    var order: [Page.ID]?
    var seen: Range<Int>
    /// How many pixels wide its pictures are. Nil if they are as wide as at the left.
    var width: Int?
  }

  /// What there is of one page. Only what shows that page is worked out again when it changes.
  @Observable
  final class Cell { fileprivate(set) var images = PageImages() }

  private var cells: [Page.ID: Cell] = [:]
  /// All of the document, also those that aren't in the copy, and how they lie.
  private var pages: [Page.ID: Page] = [:]
  private var order: [Page.ID] = []
  /// Counts the changes to what is seen of a page. A picture from before the last one is out of date. It never goes back,
  /// also not for a page that is deleted and brought back: a picture that was begun before that would pass for a new one.
  private var versions: [Page.ID: Int] = [:]
  private var sights: [Place: Sight] = [:]
  private var hidden: Set<Place> = []
  private var sharp: [Page.ID: SmallPicture] = [:]
  private var tiny: [Page.ID: SmallPicture] = [:]
  /// The pages that have a sharp picture or get one, and how wide it has to be.
  private var kept: [Page.ID: Int] = [:]
  private var waiting: Set<Page.ID> = []
  /// Pages that can't be drawn, so that nobody tries again and again.
  private var failed: [Page.ID: Int] = [:]
  private var isMarking = false
  private let drawer = PictureDrawer()
  private let budget: PictureBudget
  /// What the pages in view take, which nothing else can have.
  private(set) var needed = 0
  /// Called when a page has a better picture than before.
  var onSheet: (Page.ID) -> Void = { _ in }
  /// Of the first page, for the list of recent documents.
  public private(set) var cover: Data?
  private var coverOf: (look: Page.Look, marks: [Mark])?
  private var covering: Task<Void, Never>?
  /// Called when it is another one.
  var onCover: () -> Void = {}

  /// How many pixels wide the ones at the left are. What was drawn larger is as good.
  var width = Int(PagesSize.usual.thumb * 2) { didSet { if width != oldValue { plan() } } }
  /// The pages are shown as light words on dark paper. What was drawn before is drawn again from the same picture.
  var isDark = DarkPaper.isOn {
    didSet {
      guard isDark != oldValue else { return }
      for id in pages.keys { versions[id, default: 0] += 1 }
      for (id, cell) in cells {
        cell.images = PageImages(sharp: kept[id] == nil ? nil : cell.images.sharp, isDark: isDark)
      }
      plan()
    }
  }
  nonisolated static let coverWidth = 640
  /// How many screens around what is seen are ready, so that nobody who scrolls as people do comes to a page without its
  /// picture.
  private static let reach = 4

  init(budget: PictureBudget = .shared) {
    self.budget = budget
    drawer.onDrawn = { [weak self] in self?.take($1, for: $0) }
  }

  // MARK: What there is

  /// For a small page. Whoever shows it is told when there is something else.
  func images(of id: Page.ID) -> PageImages { cell(id).images }

  private func cell(_ id: Page.ID) -> Cell {
    if let known = cells[id] { return known }
    let new = Cell()
    new.images.isDark = isDark
    cells[id] = new
    return new
  }

  /// All of a page without its marks, because the desk draws those itself.
  func sheet(of page: Page) -> CGImage? { sheet(of: page.id, looking: page.look) }

  private func sheet(of id: Page.ID, looking look: Page.Look) -> CGImage? {
    [sharp[id], tiny[id]].lazy.compactMap { $0 }.first { $0.look == look }?.sheet.whole
  }

  /// The picture from before a page was turned, turned as well, until it is drawn again.
  func turnedSheet(of page: Page, from old: Page) -> CGImage? {
    guard let known = sheet(of: page.id, looking: old.look) else { return nil }
    let turns = (page.turn.count - old.turn.count + 4) % 4
    let before = CGSize(width: known.width, height: known.height)
    let size = turns % 2 == 0 ? before : CGSize(width: before.height, height: before.width)
    guard let context = PagePainter.small(Int(size.width), Int(size.height)) else { return nil }
    context.translateBy(x: size.width / 2, y: size.height / 2)
    context.rotate(by: -CGFloat(turns) * .pi / 2)
    context.draw(
      known, in: CGRect(x: -before.width / 2, y: -before.height / 2, width: before.width, height: before.height))
    return context.makeImage()
  }

  /// Whether every page that should have a picture has it.
  var isComplete: Bool { waiting.isEmpty && !isMarking }

  /// How much memory the sharp ones take, and how much the tiny ones.
  var bytes: (sharp: Int, tiny: Int) {
    (sharp.values.reduce(0) { $0 + $1.bytes }, tiny.values.reduce(0) { $0 + $1.bytes })
  }

  // MARK: What is seen

  /// - Parameters:
  ///   - seen: Which of them can be seen, counted in their order.
  ///   - order: Of all pages in that place, if it isn't that of the document.
  ///   - width: Of the pictures there, in pixels, if it isn't that of the pages at the left.
  func see(_ seen: Range<Int>, of order: [Page.ID]? = nil, in place: Place, width: Int? = nil) {
    let sight = Sight(order: order, seen: seen, width: width)
    let before = sights.updateValue(sight, forKey: place)
    guard before != sight else { return }
    plan()
    if before == nil { budget.changed(by: self) }
  }

  /// Nobody sees any pages there now.
  func leave(_ place: Place) {
    guard sights.removeValue(forKey: place) != nil else { return }
    plan()
    budget.changed(by: self)
  }

  /// Whether a place that goes on saying what lies there can be seen at all.
  func show(_ place: Place, _ isShown: Bool) {
    guard isShown == hidden.contains(place) else { return }
    if isShown { hidden.remove(place) } else { hidden.insert(place) }
    plan()
  }

  // MARK: What the pages are

  /// - Parameter all: Every page of the document in its order, and after them those that aren't in the copy.
  func update(_ all: [Page]) {
    let before = pages
    order = all.map(\.id)
    pages = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
    for id in before.keys where pages[id] == nil { forget(id) }
    for page in all {
      if let old = before[page.id], old.look != page.look || old.drawn != page.drawn { outdate(page.id) }
    }
    budget.join(self)
    plan()
  }

  /// Draws the marks of a page again in a moment, and not for every step of a drag.
  func markSoon(_ page: Page) {
    guard pages[page.id] != nil else { return }
    pages[page.id] = page
    outdate(page.id)
    guard !isMarking else { return }
    isMarking = true
    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(80)) { [weak self] in
      guard let self, isMarking else { return }
      isMarking = false
      plan()
      if let first = order.first.flatMap({ self.pages[$0] }) { Task { await self.updateCover(first) } }
    }
  }

  /// A tiny picture must not show what isn't so any more. A sharp one stays until the next one is there.
  private func outdate(_ id: Page.ID) {
    versions[id, default: 0] += 1
    if let cell = cells[id], cell.images.soft != nil { cell.images.soft = nil }
  }

  private func forget(_ id: Page.ID) {
    versions[id, default: 0] += 1
    (sharp[id], tiny[id], failed[id]) = (nil, nil, nil)
    // Whoever still holds it hears when the page is back.
    cells[id]?.images = PageImages(isDark: isDark)
  }

  // MARK: Which ones are drawn and kept

  /// Works out which pages have a sharp picture from now on, asks for those that are missing, and gives the others back.
  func plan() {
    var near: [Page.ID: (distance: Double, index: Int, width: Int)] = [:]
    for (place, sight) in sights where !hidden.contains(place) {
      let order = sight.order ?? order
      let seen = sight.seen.clamped(to: 0..<order.count)
      let screen = max(seen.count, 4)
      let reach = budget.isTight ? 0 : Self.reach * screen
      for index in max(seen.lowerBound - reach, 0)..<min(seen.upperBound + reach, order.count) {
        let steps = index < seen.lowerBound ? seen.lowerBound - index : max(index - seen.upperBound + 1, 0)
        let (distance, width) = (Double(steps) / Double(screen), sight.width ?? width)
        let known = near[order[index]]
        near[order[index]] = (
          min(distance, known?.distance ?? distance), known?.index ?? index, max(width, known?.width ?? width)
        )
      }
    }
    kept = [:]
    var jobs: [PictureDrawer.Job] = []
    var bytes = 0
    needed = 0
    for (id, place) in near.sorted(by: { ($0.value.distance, $0.value.index) < ($1.value.distance, $1.value.index) }) {
      guard let page = pages[id] else { continue }
      bytes += max(sharp[id]?.bytes ?? 0, PagePainter.bytes(of: page, width: place.width))
      if place.distance == 0 { needed = bytes } else if bytes > budget.share(of: self) { break }
      kept[id] = place.width
      if let job = job(for: page, place.width) { jobs.append(job) }
    }
    for id in sharp.keys where kept[id] == nil { giveBack(id) }
    waiting = Set(jobs.map(\.page.id))
    drawer.draw(jobs)
  }

  private func job(for page: Page, _ width: Int) -> PictureDrawer.Job? {
    let version = versions[page.id] ?? 0
    guard failed[page.id] != version else { return nil }
    guard let known = sharp[page.id], known.look == page.look, known.width >= width else {
      return PictureDrawer.Job(page: page, version: version, width: width, sheet: nil, isDark: isDark)
    }
    // Only its marks are others.
    return known.version == version
      ? nil
      : PictureDrawer.Job(page: page, version: version, width: known.width, sheet: known.sheet, isDark: isDark)
  }

  private func giveBack(_ id: Page.ID) {
    sharp[id] = nil
    cells[id]?.images = PageImages(soft: soft(id), isDark: isDark)
  }

  private func soft(_ id: Page.ID) -> Image? {
    guard let tiny = tiny[id], tiny.version == versions[id] ?? 0 else { return nil }
    return Image(decorative: tiny.marked, scale: 1)
  }

  private func take(_ drawn: PictureDrawer.Drawn?, for job: PictureDrawer.Job) {
    let id = job.page.id
    guard pages[id] != nil else { return }
    let isCurrent = job.version == versions[id] ?? 0
    if isCurrent, job.width >= kept[id] ?? 0 { waiting.remove(id) }
    guard let drawn else {
      failed[id] = job.version
      return
    }
    if let known = sharp[id], (known.version, known.width) > (job.version, job.width) { return }
    tiny[id] = drawn.tiny
    guard kept[id] != nil else {
      cells[id]?.images = PageImages(soft: soft(id), isDark: isDark)
      return
    }
    let isNew = sharp[id]?.look != job.page.look
    sharp[id] = drawn.sharp
    let cell = cell(id)
    // The tiny one stays under it while it comes.
    cell.images = PageImages(
      sharp: Image(decorative: drawn.sharp.marked, scale: 2), soft: cell.images.sharp == nil ? cell.images.soft : nil,
      isDark: isDark)
    if isNew { onSheet(id) }
  }

  /// Memory is short. Of what isn't in view only the tiny ones stay, and not even those if it is very short.
  func giveBackWhatIsNotSeen(alsoTiny: Bool) {
    plan()
    guard alsoTiny else { return }
    for id in tiny.keys where kept[id] == nil {
      tiny[id] = nil
      cells[id]?.images = PageImages(isDark: isDark)
    }
  }

  // MARK: The cover

  /// Draws the first page again for the list of recent documents, if it looks different. Returns
  /// when that is done.
  func updateCover(_ page: Page?) async {
    guard let page else { return }
    if let coverOf, coverOf.look == page.look, coverOf.marks == page.drawn {
      await covering?.value
      return
    }
    coverOf = (page.look, page.drawn)
    let before = covering
    let drawing = Task {
      await before?.value
      cover = await Task.detached(priority: .utility) { Self.cover(of: page) }.value
      onCover()
    }
    covering = drawing
    await drawing.value
  }

  nonisolated static func cover(of page: Page) -> Data? {
    // A strip of paper as long as that would take more memory than it is worth.
    guard page.size.height < page.size.width * 12,
      let sheet = PagePainter.picture(of: page, width: coverWidth),
      let context = CGContext(
        data: nil, width: sheet.width, height: sheet.height, bitsPerComponent: 8, bytesPerRow: 0,
        space: PagePainter.colours, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    PagePainter.prepare(context)
    context.draw(sheet, in: CGRect(x: 0, y: 0, width: sheet.width, height: sheet.height))
    context.scaleBy(
      x: CGFloat(sheet.width) / page.size.width, y: CGFloat(sheet.height) / page.size.height)
    page.drawMarks(in: context)
    guard let image = context.makeImage() else { return nil }
    // Print is smaller as a PNG, and photos are as a JPEG.
    let picture = NSBitmapImageRep(cgImage: image)
    return [
      picture.representation(using: .png, properties: [:]),
      picture.representation(using: .jpeg, properties: [.compressionFactor: 0.8]),
    ].compactMap { $0 }.min { $0.count < $1.count }
  }

  func stop() {
    drawer.draw([])
    (sights, pages, order, cells) = ([:], [:], [], [:])
    (sharp, tiny, kept, waiting, failed) = ([:], [:], [:], [], [:])
    isMarking = false
    budget.leave(self)
  }
}
