import AppKit
import MarginCore
import MarginUI

/// Draws an arrow, a box or a circle from one corner to the other.
///
/// Shift makes boxes and circles even and arrows level, and Option begins in the middle. What would
/// be too small to be meant isn't shown, and isn't there when the button is let go.
@MainActor
final class ShapeGesture: PointerGesture {
  private unowned let desk: DeskController
  private let page: Page
  private let options: DrawOptions
  private let start: CGPoint
  private let layer = InkLayer()
  private var mark: Mark?
  /// In points of the screen.
  private static let least: CGFloat = 6

  init(_ desk: DeskController, at start: DeskPoint) {
    self.desk = desk
    self.start = start.point
    page = start.page
    options = desk.model.inHand.draw
    layer.style(options, pixels: desk.pixels * start.scale)
    desk.pageLayers[page.id]?.live.addSublayer(layer)
  }

  func move(to point: DeskPoint) {
    let kind = Self.kind(
      options.shape, from: start, to: point.on(page), flags: point.flags, on: page.size,
      width: options.lineWidth)
    let least = point.near(Self.least)
    let isMeant =
      switch kind {
      case .box(let rect), .circle(let rect): min(rect.width, rect.height) >= least
      case .figure(let figure): min(figure.rect.width, figure.rect.height) >= least
      case .arrow(let tail, let tip), .line(let tail, let tip): hypot(tip.x - tail.x, tip.y - tail.y) >= least
      default: false
      }
    mark = isMeant ? Mark(kind, ink: options.ink, width: options.lineWidth) : nil
    mark?.isDashed = options.isDashed ? true : nil
    mark?.fill = options.shape.isClosed ? options.fill.colour : nil
    if let mark { layer.style(like: mark) }
    layer.show(mark?.linePath ?? CGMutablePath(), on: page.size)
  }

  /// All of it stays on the page. A shape that has to be even stays even at the edge.
  static func kind(
    _ shape: DrawShape, from start: CGPoint, to end: CGPoint, flags: NSEvent.ModifierFlags,
    on page: CGSize, width: CGFloat
  ) -> Mark.Kind {
    let (across, up) = (end.x - start.x, end.y - start.y)
    if shape == .arrow || shape == .line {
      func drawn(to end: CGPoint) -> Mark.Kind {
        shape == .line ? .line(from: start, to: end) : .arrow(from: start, to: end)
      }
      guard flags.contains(.shift) else { return drawn(to: end.kept(on: page, inset: width / 2)) }
      let step = CGFloat.pi / 4
      let angle = (atan2(up, across) / step).rounded() * step
      let way = CGPoint(x: cos(angle), y: sin(angle))
      let length = min(
        hypot(across, up), room(from: start.x, along: way.x, to: page.width, inset: width / 2),
        room(from: start.y, along: way.y, to: page.height, inset: width / 2))
      return drawn(to: CGPoint(x: start.x + way.x * length, y: start.y + way.y * length))
    }
    let isMiddle = flags.contains(.option)
    func limit(_ place: CGFloat, _ way: CGFloat, _ side: CGFloat) -> CGFloat {
      isMiddle ? min(place, side - place) : way < 0 ? place : side - place
    }
    let room = CGSize(
      width: limit(start.x, across, page.width), height: limit(start.y, up, page.height))
    var size = CGSize(width: min(abs(across), room.width), height: min(abs(up), room.height))
    if flags.contains(.shift) {
      let side = min(max(abs(across), abs(up)), room.width, room.height)
      size = CGSize(width: side, height: side)
    }
    let corner = CGPoint(
      x: isMiddle || across < 0 ? start.x - size.width : start.x,
      y: isMiddle || up < 0 ? start.y - size.height : start.y)
    let rect = CGRect(
      x: corner.x, y: corner.y, width: size.width * (isMiddle ? 2 : 1),
      height: size.height * (isMiddle ? 2 : 1))
    return switch shape {
    case .box: .box(rect)
    case .star: .figure(Figure(.star, in: rect))
    case .hexagon: .figure(Figure(.hexagon, in: rect))
    case .bubble: .figure(Figure(.bubble, in: rect))
    default: .circle(rect)
    }
  }

  /// How far a line can go before it reaches the edge of the page.
  private static func room(
    from place: CGFloat, along way: CGFloat, to side: CGFloat, inset: CGFloat
  ) -> CGFloat {
    guard abs(way) > 0.001 else { return .infinity }
    return max((way < 0 ? place : side - place) - inset, 0) / abs(way)
  }

  func end() {
    layer.removeFromSuperlayer()
    if let mark { desk.model.add(mark, to: page.id) }
  }

  func cancel() { layer.removeFromSuperlayer() }
}
