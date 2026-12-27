import AppKit
import IOSurface
import MarginCore

/// One mark on a page, drawn by the same code that draws it into the copy.
///
/// Each mark has a layer of its own, so a drag only moves a layer, undo can show a mark going back,
/// and the page under it never has to be drawn again. It lies in a layer that is measured in points
/// of the page, from the top left.
@MainActor
final class MarkLayer {
  let layer = StillLayer()
  private(set) var mark: Mark
  private var pixels: CGFloat = 0
  /// How large the page was. Marks are measured from its foot and layers from its top, and what lies outside isn't drawn.
  private var page = CGSize.zero
  /// The part of the page that is drawn, from its bottom left. Of a very large mark, or on a page
  /// shown very large, that is only what can be seen and a little more.
  private var drawn = CGRect.null
  private(set) var isWhole = true
  /// Under what is only drawn in part and covers words, see `layGround`.
  private var ground: CALayer?
  private nonisolated static let largest: CGFloat = 2600

  init(_ mark: Mark) {
    self.mark = mark
    if mark.isLikeInk { layer.liesLikeInk() }
  }

  /// - Parameters:
  ///   - pixels: How many pixels one point of the page gets.
  ///   - visible: The part of the page that can be seen.
  ///   - seconds: Shows how it gets there, if it was somewhere else.
  func show(
    _ new: Mark, on page: CGSize, pixels: CGFloat, visible: CGRect, moving seconds: Double? = nil
  ) {
    let old = mark
    let isSamePage = page == self.page
    let isSame = new == old && isSamePage && pixels == self.pixels && !drawn.isNull
    if isSame, isWhole || drawn.contains(visible.intersection(Self.area(of: new, on: page))) { return }
    let before = (layer.presentation() ?? layer).frame
    mark = new
    if !isSame, isSamePage, !drawn.isNull, isWhole, pixels == self.pixels, let way = shift(from: old, to: new),
      isOnPixels(way)
    {
      drawn = drawn.offsetBy(dx: way.width, dy: way.height)
      place(on: page, from: before, seconds)
      return
    }
    draw(on: page, pixels: pixels, visible: visible)
    place(on: page, from: before, drawn.isNull ? nil : seconds)
  }

  /// How far the same mark was moved, if that is all that happened to it.
  private func shift(from old: Mark, to new: Mark) -> CGSize? {
    let way = CGSize(
      width: new.frame.minX - old.frame.minX, height: new.frame.minY - old.frame.minY)
    return old.moved(by: way.width, way.height) == new ? way : nil
  }

  /// A picture moved by a part of a pixel would be blurred. It is drawn again then.
  private func isOnPixels(_ way: CGSize) -> Bool {
    [way.width * pixels, way.height * pixels].allSatisfy { abs($0 - $0.rounded()) < 0.02 }
  }

  /// What it can draw on, with room for soft edges.
  private nonisolated static func area(of mark: Mark, on page: CGSize) -> CGRect {
    mark.frame.insetBy(dx: -2, dy: -2).intersection(CGRect(origin: .zero, size: page))
  }

  private func draw(on page: CGSize, pixels: CGFloat, visible: CGRect) {
    let cut = Cut(mark, on: page, pixels: pixels, visible: visible)
    var drawing = Drawing(cut)
    drawing.picture = cut.draw(mark, on: page, pixels: pixels)
    take(drawing, pixels: pixels)
  }

  /// A mark as it is seen on the desk, and the part of the page that this shows.
  struct Drawing: @unchecked Sendable {
    fileprivate var picture: Any?
    /// Where in the picture it is, from the top left of that and as a share of it. Others can be in there as well.
    fileprivate var part = CGRect(x: 0, y: 0, width: 1, height: 1)
    fileprivate let area: CGRect
    fileprivate let isWhole: Bool

    fileprivate init(_ cut: Cut) { (area, isWhole) = (cut.area, cut.isWhole) }
  }

  private func take(_ drawing: Drawing, pixels: CGFloat) {
    self.pixels = pixels
    (drawn, isWhole) = (drawing.area, drawing.isWhole)
    layer.contents = drawing.picture
    layer.contentsRect = drawing.part
  }

  /// Whether it is shown as it is, but was drawn for the page at another size. If only a part of it was drawn, that has
  /// to be all that can be seen.
  func isOnlyAtAnotherSize(_ new: Mark, on page: CGSize, pixels: CGFloat, visible: CGRect) -> Bool {
    pixels != self.pixels && page == self.page && !drawn.isNull && new == mark
      && (isWhole || drawn.contains(visible.intersection(Self.area(of: new, on: page))))
  }

  func isDrawn(for pixels: CGFloat) -> Bool { pixels == self.pixels }

  /// Takes what was drawn of it away from the main thread. Nothing moves by that: it is the same mark, only sharper. If
  /// it is still on its way to where it is, it goes on.
  func take(_ drawing: Drawing, on page: CGSize, pixels: CGFloat) {
    take(drawing, pixels: pixels)
    self.page = page
    layer.frame = frame(on: page)
    layGround(on: page)
  }

  /// What covers words covers all of them, however large the page is shown. From close by only the part in view is drawn,
  /// and the paper can get smaller before the next picture is there. So a plain ground lies there as well, as large as
  /// the cover is. It ends a pixel before that, because the picture has the exact edges.
  private func layGround(on page: CGSize) {
    let edge = 1 / max(pixels, 0.01)
    guard !isWhole, let cover = mark.cover,
      case let area = cover.area.intersection(CGRect(origin: .zero, size: page)).insetBy(dx: edge, dy: edge),
      !area.isNull, area.width > 0, area.height > 0
    else {
      ground?.removeFromSuperlayer()
      ground = nil
      return
    }
    let ground = ground ?? StillLayer()
    if ground.superlayer == nil { layer.addSublayer(ground) }
    self.ground = ground
    let frame = frame(on: page)
    ground.backgroundColor = cover.paper?.colour ?? CGColor(gray: 0, alpha: 1)
    ground.frame = CGRect(
      x: area.minX - frame.minX, y: page.height - area.maxY - frame.minY, width: area.width, height: area.height)
  }

  /// The layers of many marks that come at once, such as all that are on a page when it comes into view. They are there
  /// together with their page, and never after it.
  static func layers(of marks: [Mark], on page: CGSize, pixels: CGFloat, visible: CGRect) -> [MarkLayer] {
    let drawings = drawings(of: marks, on: page, pixels: pixels, visible: visible, isAwaited: true)
    return zip(marks, drawings).map { mark, drawing in
      let layer = MarkLayer(mark)
      layer.take(drawing, on: page, pixels: pixels)
      return layer
    }
  }

  /// A page can have thousands, so several are drawn at the same time.
  ///
  /// They are drawn beside each other into one picture, in memory that the screen reads by itself. Each by itself would
  /// be handed over by itself, and for forty of them that keeps the main thread busy for more than one picture of the
  /// screen.
  ///
  /// - Parameter isAwaited: The main thread waits for them, so they get every thread there is. Otherwise they leave the
  ///   others to whoever draws what is seen meanwhile.
  nonisolated static func drawings(
    of marks: [Mark], on page: CGSize, pixels: CGFloat, visible: CGRect, isAwaited: Bool = false
  ) -> [Drawing] {
    let cuts = marks.map { Cut($0, on: page, pixels: pixels, visible: visible) }
    var drawings = cuts.map(Drawing.init)
    let together = Together(cuts)
    together?.surface.lock(options: [], seed: nil)
    defer { together?.surface.unlock(options: [], seed: nil) }
    drawings.withUnsafeMutableBufferPointer { drawings in
      nonisolated(unsafe) let drawings = drawings
      let parts = marks.count < 32 ? 1 : isAwaited ? 16 : marks.count < 200 ? 1 : 3
      DispatchQueue.concurrentPerform(iterations: parts) { part in
        for index in stride(from: part, to: marks.count, by: parts) {
          let (mark, cut) = (marks[index], cuts[index])
          if let together {
            cut.draw(mark, on: page, pixels: pixels, into: together, at: index)
            drawings[index].picture = together.surface
            drawings[index].part = together.part(index, cut)
          } else {
            drawings[index].picture = cut.draw(mark, on: page, pixels: pixels)
          }
        }
      }
    }
    return drawings
  }

  /// What is drawn of a mark at a size, in whole pixels of the page. They are counted from its top left as the tiles
  /// are.
  fileprivate struct Cut: Sendable {
    let left: CGFloat
    let top: CGFloat
    let width: CGFloat
    let height: CGFloat
    /// The same in points of the page, from its bottom left. Null if nothing of it is seen.
    let area: CGRect
    let isWhole: Bool

    init(_ mark: Mark, on page: CGSize, pixels: CGFloat, visible: CGRect) {
      var area = MarkLayer.area(of: mark, on: page)
      isWhole = max(area.width, area.height) * pixels <= MarkLayer.largest
      if !isWhole {
        area = area.intersection(
          visible.insetBy(dx: -visible.width * 0.3, dy: -visible.height * 0.3))
      }
      guard !area.isNull, area.width > 0, area.height > 0 else {
        (left, top, width, height, self.area) = (0, 0, 0, 0, .null)
        return
      }
      left = (area.minX * pixels).rounded(.down)
      top = ((page.height - area.maxY) * pixels).rounded(.down)
      width = (area.maxX * pixels).rounded(.up) - left
      height = ((page.height - area.minY) * pixels).rounded(.up) - top
      self.area = CGRect(
        x: left / pixels, y: page.height - (top + height) / pixels, width: width / pixels,
        height: height / pixels)
    }

    /// A picture of its own.
    func draw(_ mark: Mark, on page: CGSize, pixels: CGFloat) -> CGImage? {
      draw(mark, on: page, pixels: pixels, memory: nil, rowBytes: 0)?.makeImage()
    }

    func draw(_ mark: Mark, on page: CGSize, pixels: CGFloat, into together: Together, at index: Int) {
      let (x, y) = together.corners[index]
      let row = together.surface.bytesPerRow
      draw(mark, on: page, pixels: pixels, memory: together.surface.baseAddress + y * row + x * 4, rowBytes: row)?
        .flush()
    }

    private func draw(
      _ mark: Mark, on page: CGSize, pixels: CGFloat, memory: UnsafeMutableRawPointer?, rowBytes: Int
    ) -> CGContext? {
      guard width > 0, height > 0,
        let context = CGContext(
          data: memory, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: rowBytes,
          space: PagePainter.colours,
          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
            | CGBitmapInfo.byteOrder32Little.rawValue)
      else { return nil }
      PagePainter.prepare(context)
      context.translateBy(x: -left, y: top + height - page.height * pixels)
      context.scaleBy(x: pixels, y: pixels)
      context.clip(to: CGRect(origin: .zero, size: page))
      mark.draw(in: context)
      return context
    }
  }

  /// One picture with many marks in it, in rows.
  fileprivate struct Together: @unchecked Sendable {
    // Each mark is drawn into a place of its own, and nothing is written after that.
    let surface: IOSurface
    /// Where each of them begins, from the top left.
    let corners: [(x: Int, y: Int)]
    /// Between them, so that none shines into another while they are seen at a size in between.
    private static let gap = 3
    private static let mostPixels = 16_000_000

    /// Nil if they need more memory than one picture should have. Then each has its own.
    init?(_ cuts: [Cut]) {
      let sizes = cuts.map { (width: Int($0.width) + Self.gap, height: Int($0.height) + Self.gap) }
      let all = sizes.reduce(0) { $0 + $1.width * $1.height }
      guard let widest = sizes.map(\.width).max(), all > 0, all < Self.mostPixels else { return nil }
      let width = min(max(widest, Int(Double(all).squareRoot() * 1.2)), 8_192)
      var corners = Array(repeating: (x: 0, y: 0), count: sizes.count)
      var (x, y, row) = (0, 0, 0)
      // Those of the same height in one row leave the least room between them.
      for index in sizes.indices.sorted(by: { sizes[$0].height > sizes[$1].height }) {
        if x + sizes[index].width > width { (x, y, row) = (0, y + row, 0) }
        corners[index] = (x, y)
        (x, row) = (x + sizes[index].width, max(row, sizes[index].height))
      }
      guard y + row <= 8_192, let surface = PagePainter.surface(width, y + row) else { return nil }
      (self.surface, self.corners) = (surface, corners)
    }

    func part(_ index: Int, _ cut: Cut) -> CGRect {
      let (width, height) = (CGFloat(surface.width), CGFloat(surface.height))
      return CGRect(
        x: CGFloat(corners[index].x) / width, y: CGFloat(corners[index].y) / height, width: cut.width / width,
        height: cut.height / height)
    }
  }

  private func frame(on page: CGSize) -> CGRect {
    // If nothing of a cover was in view, there is only its ground, and that needs a place as well.
    let drawn = drawn.isNull && mark.cover != nil ? Self.area(of: mark, on: page) : drawn
    return CGRect(x: drawn.minX, y: page.height - drawn.maxY, width: drawn.width, height: drawn.height)
  }

  private func place(on page: CGSize, from before: CGRect, _ seconds: Double?) {
    self.page = page
    defer { layGround(on: page) }
    let frame = frame(on: page)
    guard let seconds, !before.isEmpty else {
      layer.removeAnimation(forKey: "glide")
      layer.removeAnimation(forKey: "resize")
      layer.frame = frame
      return
    }
    Glide.resize(layer, to: CGRect(origin: .zero, size: frame.size), seconds: seconds)
    Glide.move(layer, to: CGPoint(x: frame.midX, y: frame.midY), seconds: seconds)
  }
}
