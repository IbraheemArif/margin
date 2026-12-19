import AppKit
import MarginCore

/// Moves marks, also from one page to another.
@MainActor
final class MoveGesture: PointerGesture {
  private unowned let desk: DeskController
  private let marks: [Mark.ID]
  private let start: DeskPoint
  /// All of them were on the page where the drag began, and go to the one under the pointer.
  /// Otherwise each stays on its own.
  private let goTogether: Bool
  private let gesture = Packet.Gesture()

  init(_ desk: DeskController, _ marks: [Mark.ID], at start: DeskPoint) {
    self.desk = desk
    self.marks = marks
    self.start = start
    goTogether = marks.allSatisfy { start.page[$0] != nil }
  }

  func move(to point: DeskPoint) {
    let packet = desk.model.packet
    // They may have been deleted or undone meanwhile.
    let marks = marks.filter { packet.page(with: $0) != nil }
    guard !marks.isEmpty else { return }
    let place = goTogether ? point.point : point.on(start.page)
    var way = CGSize(width: place.x - start.point.x, height: place.y - start.point.y)
    if point.flags.contains(.shift) {
      if abs(way.width) > abs(way.height) { way.height = 0 } else { way.width = 0 }
    }
    desk.model.move(marks, by: way, to: goTogether ? point.page.id : nil, during: gesture)
  }

  func end() {}
  func cancel() { desk.model.cancel(gesture) }
}

/// Drags a handle of the selected mark.
@MainActor
final class ResizeGesture: PointerGesture {
  private unowned let desk: DeskController
  private let mark: Mark.ID
  private let handle: Mark.Handle
  private let page: Page
  /// From the pointer to the handle, so that the handle doesn't jump when it is taken.
  private var grip: CGSize
  private let gesture = Packet.Gesture()
  /// The words under a highlight, while it lies on them. Its ends go from letter to letter then.
  private var words: (text: PrintedText, letters: Range<Int>)?

  init?(_ desk: DeskController, _ id: Mark.ID, _ handle: Mark.Handle, at start: DeskPoint) {
    guard let mark = start.page[id] else { return nil }
    self.desk = desk
    self.mark = id
    self.handle = handle
    page = start.page
    let place = mark.handles[handle] ?? start.point
    grip = CGSize(width: place.x - start.point.x, height: place.y - start.point.y)
    if let lines = mark.highlight, let text = desk.model.texts.text(on: page),
      let letters = text.letters(under: lines), let ends = lines.ends
    {
      words = (text, letters)
      // The handle is at the corner of the line, and the letters are looked for half way up.
      let middle = handle == .start ? ends.start : ends.end
      grip = CGSize(width: middle.x - start.point.x, height: middle.y - start.point.y)
    }
  }

  func move(to point: DeskPoint) {
    guard desk.model.page(page.id)?[mark] != nil else { return }
    let place = point.on(page)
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

  func end() { if words != nil { desk.model.join(mark, during: gesture) } }
  func cancel() { desk.model.cancel(gesture) }
}
