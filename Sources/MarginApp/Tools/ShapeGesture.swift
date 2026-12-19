import AppKit
import MarginCore
import MarginUI

/// Draws an arrow, a box or a circle from one corner to the other.
///
/// Shift makes boxes and circles even and arrows level, and Option begins in the middle.
@MainActor
final class ShapeGesture: PointerGesture {
  private unowned let desk: DeskController
  private let page: Page
  private let sheet: DeskLayout.Sheet
  private let options: DrawOptions
  private let start: DeskPoint
  private let layer = InkLayer()
  private var mark: Mark?

  init(_ desk: DeskController, at start: DeskPoint, _ sheet: DeskLayout.Sheet) {
    self.desk = desk
    self.start = start
    self.sheet = sheet
    page = start.page
    options = desk.model.options.draw
    layer.style(options, pixels: desk.pixels * sheet.scale.width)
    desk.pageLayers[page.id]?.live.addSublayer(layer)
  }

  func move(to point: DeskPoint) {
    let end = point.on(sheet, page).point
    mark = Mark(
      Self.kind(options.shape, from: start.point, to: end, flags: point.flags),
      ink: options.colour.ink, width: options.lineWidth)
    if let mark { layer.show(mark.linePath, on: page.size) }
  }

  static func kind(
    _ shape: DrawShape, from start: CGPoint, to end: CGPoint, flags: NSEvent.ModifierFlags
  ) -> Mark.Kind {
    var end = end
    let (across, up) = (end.x - start.x, end.y - start.y)
    if shape == .arrow {
      if flags.contains(.shift) {
        let step = CGFloat.pi / 4
        let angle = (atan2(up, across) / step).rounded() * step
        let length = hypot(across, up)
        end = CGPoint(x: start.x + length * cos(angle), y: start.y + length * sin(angle))
      }
      return .arrow(from: start, to: end)
    }
    var size = CGSize(width: across, height: up)
    if flags.contains(.shift) {
      let side = max(abs(across), abs(up))
      size = CGSize(width: across < 0 ? -side : side, height: up < 0 ? -side : side)
    }
    var rect = CGRect(origin: start, size: size).standardized
    if flags.contains(.option) {
      rect = CGRect(
        x: start.x - rect.width, y: start.y - rect.height, width: rect.width * 2,
        height: rect.height * 2)
    }
    return shape == .box ? .box(rect) : .circle(rect)
  }

  func end(at point: DeskPoint) {
    layer.removeFromSuperlayer()
    guard point.distance(to: start) > 3, let mark else { return desk.click(at: start) }
    desk.model.add(mark, to: page.id)
  }

  func cancel() { layer.removeFromSuperlayer() }
}
