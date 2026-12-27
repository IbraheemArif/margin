import AppKit
import MarginUI

/// Two fingers on the trackpad, or a wheel, while one page is shown at a time.
struct PageTurn {
  /// How far they went where nothing can be scrolled any more.
  var way: CGFloat = 0
  /// One movement either scrolls a large page or turns to the next, and never both.
  var hasScrolled = false
  var hasTurned = false
  /// Of the last report. Some mice don't say where a movement begins and ends.
  var time: TimeInterval = 0

  /// Far enough to be meant.
  static let least: CGFloat = 36
  static let pause: TimeInterval = 0.25
}

// One page has the window for itself. A movement turns to the next one, and the paper always comes to rest at a page.
extension DeskController {
  /// Where the desk can come to rest. A page that is larger than the window can be scrolled, but not past its edges.
  func rest(at point: CGPoint) -> CGPoint {
    var point = within(point)
    guard model.isPaged, let stop = layout.stop(at: point.y) else { return point }
    point.y = min(max(point.y, stop.lowerBound), stop.upperBound - viewport.height)
    return point
  }

  /// Returns false if pages aren't shown one at a time, and the paper moves as always.
  func turnPages(with event: NSEvent) -> Bool {
    guard model.isPaged else { return false }
    // Two fingers that lead the size of the page have touched down, and turn nothing.
    guard leader == nil else { return true }
    let isSilent = event.phase.isEmpty && event.momentumPhase.isEmpty
    if event.phase == .began || event.phase == .mayBegin
      || isSilent && event.timestamp - pageTurn.time > PageTurn.pause
    {
      pageTurn = PageTurn()
    }
    pageTurn.time = event.timestamp
    guard !pageTurn.hasTurned else { return true }
    let isFine = event.hasPreciseScrollingDeltas
    let way = CGSize(
      width: -event.scrollingDeltaX * (isFine ? 1 : 48), height: -event.scrollingDeltaY * (isFine ? 1 : 48))
    let start = resting
    let end = rest(at: CGPoint(x: start.x + way.width, y: start.y + way.height))
    if abs(end.x - start.x) > 0.5 || abs(end.y - start.y) > 0.5 {
      pageTurn.hasScrolled = true
      userScrolls()
      scroll(to: end)
      return true
    }
    // What rolls on after the fingers are lifted turns nothing.
    guard !pageTurn.hasScrolled, event.momentumPhase.isEmpty else { return true }
    pageTurn.way += abs(way.height) >= abs(way.width) ? way.height : way.width
    if abs(pageTurn.way) >= PageTurn.least {
      pageTurn.hasTurned = true
      model.goToPage(after: pageTurn.way > 0 ? 1 : -1)
    }
    return true
  }

  /// A key. Returns false if pages aren't shown one at a time.
  func turnPages(across: CGFloat, down: CGFloat) -> Bool {
    guard model.isPaged else { return false }
    let pages = model.packet.pages
    if abs(down) >= layout.size.height {
      (down < 0 ? pages.first : pages.last).map { model.go(to: $0.id) }
      return true
    }
    let start = resting
    let end = rest(at: CGPoint(x: start.x + across, y: start.y + down))
    if abs(end.x - start.x) > 0.5 || abs(end.y - start.y) > 0.5 {
      go(to: end, isGentle: true)
    } else {
      model.goToPage(after: down + across > 0 ? 1 : -1)
    }
    return true
  }

  /// Something else left the paper between two pages, such as the bar at the right.
  func comeToRest() {
    guard model.isPaged, !glider.isMoving, pinch == nil, gesture == nil else { return }
    guard NSEvent.pressedMouseButtons == 0 else { return settleSoon() }
    let end = rest(at: origin)
    if abs(end.y - origin.y) > 0.5 { go(to: end, isGentle: true) }
  }

  /// Shows one page at a time, or all under one another again.
  func show(paged isPaged: Bool) {
    guard model.isPaged != isPaged else { return }
    if isPaged { layPages(columns: 1, isPaged: true, as: .page) } else { showAsBefore() }
  }
}
