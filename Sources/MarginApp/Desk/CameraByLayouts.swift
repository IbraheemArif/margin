import AppKit
import MarginCore
import QuartzCore

/// The other way to come close, to be measured against the flight of the layers: the desk is laid out again for every
/// picture of the screen, as a pinch does it, and nothing but the movement is done on the way.
struct LayoutFlight {
  let flight: Flight
  let next: DeskLayout
  let end: CGPoint
  let page: Page.ID
  /// A place on that page, and where it lies on the desk in the end.
  let point: CGPoint
  let onDesk: CGPoint
}

extension DeskController {
  /// `MARGIN_CAMERA=layouts` chooses it.
  static let fliesByLayouts = ProcessInfo.processInfo.environment["MARGIN_CAMERA"] == "layouts"

  func glideByLayouts(_ flight: Flight, to next: DeskLayout, at end: CGPoint, around page: Page.ID, level: CGFloat) {
    guard let sheet = next.index(of: page).map({ next.sheets[$0] }) else { return }
    let point = CGPoint(x: sheet.size.width / 2, y: level)
    layoutFlight = LayoutFlight(
      flight: flight, next: next, end: end, page: page, point: point, onDesk: sheet.onDesk(point))
    flightBeat.go(on: view.window?.screen) { [weak self] in self?.layoutFlightBeats() }
    layoutFlightBeats()
  }

  func finishLayoutFlight() {
    guard let way = layoutFlight else { return }
    flightBeat.stop()
    layoutFlight = nil
    lay(out: way.next, keeping: nil, at: way.end, moves: false)
    updateMargin()
    showVisible()
    overlay.update(self)
    typing.place()
    showPointer()
  }

  private func layoutFlightBeats() {
    guard let way = layoutFlight else { return flightBeat.stop() }
    let time = CACurrentMediaTime()
    guard time - way.flight.start < way.flight.duration else { return finishLayoutFlight() }
    let behind = way.flight.behind(at: time)
    let larger = 1 + behind.scale
    // Between two blanks the pages lie as they do, and the paper is only scrolled.
    if way.next == layout, abs(behind.scale) < 0.000_001 {
      scroll(to: CGPoint(x: way.end.x - behind.shift.dx, y: way.end.y - behind.shift.dy))
      return typing.place()
    }
    let seen = CGPoint(
      x: larger * way.onDesk.x + behind.shift.dx - way.end.x, y: larger * way.onDesk.y + behind.shift.dy - way.end.y)
    lay(
      out: makeLayout(zoom: way.next.zoom * larger), keeping: Anchor(page: way.page, point: way.point, seen: seen),
      moves: false)
    showVisible(isResting: false)
    typing.place()
  }
}
