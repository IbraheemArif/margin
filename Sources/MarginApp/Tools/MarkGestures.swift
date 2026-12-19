import AppKit
import MarginCore

/// Moves marks that are on the pages.
@MainActor
final class MoveGesture: PointerGesture {
  private unowned let desk: DeskController
  private let marks: [Mark.ID]
  private let start: DeskPoint
  private let sheet: DeskLayout.Sheet
  private let gesture = Packet.Gesture()
  private var hasMoved = false
  /// What to do if it turns out to be only a click.
  private let onClick: () -> Void

  init(
    _ desk: DeskController, _ marks: [Mark.ID], at start: DeskPoint, _ sheet: DeskLayout.Sheet,
    onClick: @escaping () -> Void = {}
  ) {
    self.desk = desk
    self.marks = marks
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
    if !marks.isEmpty { desk.model.move(marks, by: way, during: gesture) }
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
  private var grip: CGSize
  private let gesture = Packet.Gesture()
  /// The words under a highlight, while it lies on them. Its ends go from letter to letter then.
  private var words: (text: PrintedText, letters: Range<Int>)?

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
    if case .highlight(let lines) = mark.kind, let text = desk.model.texts.text(on: page),
      let letters = text.letters(under: lines), let ends = lines.ends
    {
      words = (text, letters)
      // The handle is at the corner of the line, and the letters are looked for half way up.
      let middle = handle == .start ? ends.start : ends.end
      grip = CGSize(width: middle.x - start.point.x, height: middle.y - start.point.y)
    }
  }

  func move(to point: DeskPoint) {
    let place = point.on(sheet, page).point
    let end = CGPoint(x: place.x + grip.width, y: place.y + grip.height)
    if let words { return stretch(over: words.text, from: words.letters, to: end) }
    desk.model.resize(
      mark, handle, to: end,
      keepingShape: point.flags.contains(.shift), during: gesture)
  }

  private func stretch(over text: PrintedText, from letters: Range<Int>, to place: CGPoint) {
    let index = text.index(at: place)
    // Dragged past its other end, it goes on from there.
    let fixed = handle == .start ? letters.upperBound : letters.lowerBound
    let chosen = min(index, fixed)..<max(index, fixed)
    guard let lines = text.highlight(of: chosen, except: page.blackAreas) else { return }
    desk.model.relay(mark, over: lines, during: gesture)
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
