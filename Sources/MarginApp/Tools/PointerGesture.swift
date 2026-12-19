import AppKit
import MarginCore

/// Where the pointer is: the page under it, or the nearest one, and the place on that page.
struct DeskPoint {
  var page: Page
  /// On the page as it is seen. It may lie outside.
  var point: CGPoint
  /// On the desk, as the pages lie on it now.
  var desk: CGPoint
  var layout: DeskLayout
  /// Points of the screen for one point of the page.
  var scale: CGFloat
  var time: TimeInterval
  var flags: NSEvent.ModifierFlags

  var isOnPage: Bool { CGRect(origin: .zero, size: page.size).contains(point) }
  /// How near is near enough for a click, however small the page is shown.
  func near(_ points: CGFloat) -> CGFloat { points / scale }

  /// The same place, measured on another page: the one where a gesture began.
  func on(_ page: Page) -> CGPoint {
    layout.index(of: page.id).map { layout.sheets[$0].onPage(desk) } ?? point
  }

  /// How far the pointer has gone over the paper, in points of the screen. If the paper was scrolled
  /// or made larger under it, it has gone somewhere else too.
  func distance(from start: DeskPoint) -> CGFloat {
    let here = on(start.page)
    return hypot(here.x - start.point.x, here.y - start.point.y) * scale
  }

  /// The nearest place on the paper, for a drag that begins a little beside it.
  var keptOnPage: DeskPoint {
    var kept = self
    kept.point = point.kept(on: page.size)
    return kept
  }
}

/// What happens between pressing the button and letting it go.
@MainActor
protocol PointerGesture: AnyObject {
  /// Also called when the paper moves under a pointer that is still, and once more when the button
  /// is let go.
  func move(to point: DeskPoint)
  /// What can be seen now stays.
  func end()
  /// Leaves everything as it was before the button was pressed.
  func cancel()
  /// Whether the desk scrolls along when the pointer is at the edge of the window.
  var scrollsAlong: Bool { get }
}

extension PointerGesture {
  var scrollsAlong: Bool { true }
}
