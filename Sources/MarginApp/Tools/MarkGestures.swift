import AppKit
import MarginCore

/// Moves a mark that is on the page.
@MainActor
final class MoveGesture: PointerGesture {
  private unowned let desk: DeskController
  private let mark: Mark
  private let start: DeskPoint
  private let sheet: DeskLayout.Sheet
  private let gesture = Packet.Gesture()
  private var hasMoved = false
  /// What to do if it turns out to be only a click.
  private let onClick: () -> Void

  init(
    _ desk: DeskController, _ mark: Mark, at start: DeskPoint, _ sheet: DeskLayout.Sheet,
    onClick: @escaping () -> Void = {}
  ) {
    self.desk = desk
    self.mark = mark
    self.start = start
    self.sheet = sheet
    self.onClick = onClick
  }

  func move(to point: DeskPoint) {
    guard hasMoved || point.distance(to: start) > 3 else { return }
    hasMoved = true
    let place = point.on(sheet, start.page).point
    var way = CGSize(width: place.x - start.point.x, height: place.y - start.point.y)
    if point.flags.contains(.shift) {
      if abs(way.width) > abs(way.height) { way.height = 0 } else { way.width = 0 }
    }
    // An answer belongs to its blank.
    if mark.answer == nil { desk.model.move(mark.id, by: way, during: gesture) }
  }

  func end(at point: DeskPoint) { if !hasMoved { onClick() } }
  func cancel() { desk.model.cancel(gesture) }
}

/// Drags a handle of the selected mark.
@MainActor
final class ResizeGesture: PointerGesture {
  private unowned let desk: DeskController
  private let mark: Mark.ID
  private let handle: Mark.Handle
  private let sheet: DeskLayout.Sheet
  private let page: Page
  /// From the pointer to the handle, so that the handle doesn't jump when it is taken.
  private let grip: CGSize
  private let gesture = Packet.Gesture()

  init(
    _ desk: DeskController, _ mark: Mark, _ handle: Mark.Handle, at start: DeskPoint,
    _ sheet: DeskLayout.Sheet
  ) {
    self.desk = desk
    self.mark = mark.id
    self.handle = handle
    self.sheet = sheet
    page = start.page
    let place = mark.handles[handle] ?? start.point
    grip = CGSize(width: place.x - start.point.x, height: place.y - start.point.y)
  }

  func move(to point: DeskPoint) {
    let place = point.on(sheet, page).point
    desk.model.resize(
      mark, handle, to: CGPoint(x: place.x + grip.width, y: place.y + grip.height),
      keepingShape: point.flags.contains(.shift), during: gesture)
  }

  func end(at point: DeskPoint) {}
  func cancel() { desk.model.cancel(gesture) }
}

/// A press that only means something if the pointer stays where it is.
@MainActor
final class ClickGesture: PointerGesture {
  private let start: DeskPoint
  private let action: () -> Void
  private var isClick = true
  var scrollsAlong: Bool { false }

  init(at start: DeskPoint, _ action: @escaping () -> Void) {
    self.start = start
    self.action = action
  }

  func move(to point: DeskPoint) { if point.distance(to: start) > 6 { isClick = false } }
  func end(at point: DeskPoint) { if isClick { action() } }
  func cancel() {}
}
