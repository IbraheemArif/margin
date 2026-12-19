import AppKit
import MarginCore

/// Where the pointer is: the page under it, or the nearest one, and the place on that page.
struct DeskPoint {
  var page: Page
  /// On the page as it is seen. It may lie outside.
  var point: CGPoint
  /// In points of the desk, for telling a click from a drag.
  var desk: CGPoint
  /// Points of the screen for one point of the page.
  var scale: CGFloat
  var time: TimeInterval
  var flags: NSEvent.ModifierFlags

  var isOnPage: Bool { CGRect(origin: .zero, size: page.size).contains(point) }
  /// How near is near enough for a click, however small the page is shown.
  func near(_ points: CGFloat) -> CGFloat { points / scale }
}

/// What happens between pressing the button and letting it go.
@MainActor
protocol PointerGesture: AnyObject {
  func move(to point: DeskPoint)
  func end(at point: DeskPoint)
  /// Leaves everything as it was before the button was pressed.
  func cancel()
  /// Whether the desk scrolls along when the pointer leaves the window.
  var scrollsAlong: Bool { get }
}

extension PointerGesture {
  var scrollsAlong: Bool { true }
}

extension DeskPoint {
  func distance(to other: DeskPoint) -> CGFloat {
    hypot(desk.x - other.desk.x, desk.y - other.desk.y)
  }

  /// The same place, but on the page where a gesture began.
  func on(_ sheet: DeskLayout.Sheet, _ page: Page) -> DeskPoint {
    var point = self
    point.page = page
    point.point = sheet.onPage(desk)
    return point
  }
}
