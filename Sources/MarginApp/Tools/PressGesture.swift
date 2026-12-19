import AppKit
import MarginCore

/// A press on the paper that can still become a click or a drag. It is a click until the pointer has
/// gone a few points, because no hand is perfectly still.
@MainActor
final class PressGesture: PointerGesture {
  private unowned let desk: DeskController
  private let press: Press
  private let start: DeskPoint
  private var isClick = true
  /// Where the pointer was before it was clear that this is a drag. A line begins with all of them.
  private var before: [DeskPoint] = []
  private(set) var drag: (any PointerGesture)?
  var scrollsAlong: Bool { drag?.scrollsAlong ?? false }

  /// How far a hand may slip during a click.
  static let slip: CGFloat = 3

  init(_ desk: DeskController, _ press: Press, at start: DeskPoint) {
    self.desk = desk
    self.press = press
    self.start = start
  }

  func move(to point: DeskPoint) {
    if let drag { return drag.move(to: point) }
    before.append(point)
    let distance = point.distance(from: start)
    guard distance > Self.slip, isClick else { return }
    switch press.drag {
    // Someone who goes away before letting go has thought better of it.
    case .nothing: isClick = distance <= Self.slip * 2
    case .asClick: break
    default:
      isClick = false
      drag = desk.begin(press.drag, at: start)
      for point in before { drag?.move(to: point) }
    }
  }

  func end() {
    if let drag { drag.end() } else if isClick { desk.click(press.click, at: start) }
  }

  func cancel() { drag?.cancel() }
}
