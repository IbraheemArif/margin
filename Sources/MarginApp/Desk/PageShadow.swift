import AppKit
import MarginUI

/// The shadow a page casts on the desk.
///
/// It is drawn once and stretched, because the screen would otherwise blur a whole page for each
/// page and each frame while someone scrolls.
@MainActor
enum PageShadow {
  private static let reach: CGFloat = 110
  private static let corner: CGFloat = 80
  static let side = 2 * (reach + corner) + 4

  private static let picture: CGImage? = {
    let pixels: CGFloat = 2
    guard
      let context = CGContext(
        data: nil, width: Int(side * pixels), height: Int(side * pixels), bitsPerComponent: 8,
        bytesPerRow: 0, space: PagePainter.colours,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    let page = CGRect(x: reach, y: reach, width: side - 2 * reach, height: side - 2 * reach)
    context.scaleBy(x: pixels, y: pixels)
    for shadow in CastShadow.page {
      context.saveGState()
      // The caster lies far outside, so that only its shadow is drawn.
      let away = side * 2
      context.setShadow(
        offset: CGSize(width: (away + shadow.x) * pixels, height: -shadow.y * pixels),
        blur: shadow.blur * pixels, color: Palette.shade.opacity(shadow.strength).cgColor)
      context.setFillColor(CGColor(gray: 0, alpha: 1))
      context.fill(page.insetBy(dx: -shadow.spread, dy: -shadow.spread).offsetBy(dx: -away, dy: 0))
      context.restoreGState()
    }
    return context.makeImage()
  }()

  static func layer() -> CALayer {
    let layer = StillLayer()
    layer.contents = picture
    layer.contentsScale = 2
    let edge = (reach + corner) / side
    layer.contentsCenter = CGRect(x: edge, y: edge, width: 1 - 2 * edge, height: 1 - 2 * edge)
    return layer
  }

  /// The corners can't be narrower than they were drawn, so a page with less room between them has a smaller shadow.
  private static func size(for page: CGSize) -> CGFloat {
    max(min(min(page.width, page.height) / (2 * corner + 4), 1), 0.01)
  }

  static func frame(around page: CGRect) -> CGRect {
    let reach = reach * size(for: page.size)
    return page.insetBy(dx: -reach, dy: -reach)
  }

  static func fit(_ layer: CALayer, around page: CGRect) { layer.contentsScale = 2 / size(for: page.size) }
}

extension DeskController {
  /// Puts a shadow round its page where that is seen. While a hand leads the size the page is seen elsewhere than it is
  /// laid out, and its shadow reaches as far over the desk as always.
  ///
  /// - Parameter sheet: The page as it is laid out.
  func placeShadow(_ shadow: CALayer, of sheet: DeskLayout.Sheet) {
    let seen = ledPlace(of: ledSheet(sheet).frame)
    shadow.frame = PageShadow.frame(around: seen)
    PageShadow.fit(shadow, around: seen)
  }
}
