import AppKit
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
  /// The part of the page that is drawn, from its bottom left. Of a very large mark, or on a page
  /// shown very large, that is only what can be seen and a little more.
  private var drawn = CGRect.null
  private var isWhole = true
  private static let largest: CGFloat = 2600

  init(_ mark: Mark) { self.mark = mark }

  /// - Parameters:
  ///   - pixels: How many pixels one point of the page gets.
  ///   - visible: The part of the page that can be seen.
  ///   - seconds: Shows how it gets there, if it was somewhere else.
  func show(
    _ new: Mark, on page: CGSize, pixels: CGFloat, visible: CGRect, moving seconds: Double? = nil
  ) {
    let old = mark
    let isSame = new == old && pixels == self.pixels && !drawn.isNull
    if isSame, isWhole || drawn.contains(visible.intersection(area(of: new, on: page))) { return }
    let before = (layer.presentation() ?? layer).frame
    mark = new
    if !isSame, !drawn.isNull, isWhole, pixels == self.pixels, let way = shift(from: old, to: new),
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
  private func area(of mark: Mark, on page: CGSize) -> CGRect {
    mark.frame.insetBy(dx: -2, dy: -2).intersection(CGRect(origin: .zero, size: page))
  }

  private func draw(on page: CGSize, pixels: CGFloat, visible: CGRect) {
    self.pixels = pixels
    var area = area(of: mark, on: page)
    isWhole = max(area.width, area.height) * pixels <= Self.largest
    if !isWhole {
      area = area.intersection(
        visible.insetBy(dx: -visible.width * 0.3, dy: -visible.height * 0.3))
    }
    guard !area.isNull, area.width > 0, area.height > 0 else {
      drawn = .null
      layer.contents = nil
      return
    }
    // Begins and ends on whole pixels of the page, counted from its top left as the tiles are.
    let left = (area.minX * pixels).rounded(.down)
    let top = ((page.height - area.maxY) * pixels).rounded(.down)
    let width = (area.maxX * pixels).rounded(.up) - left
    let height = ((page.height - area.minY) * pixels).rounded(.up) - top
    guard
      let context = CGContext(
        data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0,
        space: PagePainter.colours,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
          | CGBitmapInfo.byteOrder32Little.rawValue)
    else { return }
    PagePainter.prepare(context)
    context.translateBy(x: -left, y: top + height - page.height * pixels)
    context.scaleBy(x: pixels, y: pixels)
    context.clip(to: CGRect(origin: .zero, size: page))
    mark.draw(in: context)
    layer.contents = context.makeImage()
    drawn = CGRect(
      x: left / pixels, y: page.height - (top + height) / pixels, width: width / pixels,
      height: height / pixels)
  }

  private func place(on page: CGSize, from before: CGRect, _ seconds: Double?) {
    let frame = CGRect(
      x: drawn.minX, y: page.height - drawn.maxY, width: drawn.width, height: drawn.height)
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
