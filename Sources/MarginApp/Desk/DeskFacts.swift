import CoreGraphics
import MarginCore
import MarginUI

// What tests and the tools for developers want to know.

extension DeskController {
  /// Where a place on a page is in the window, from its bottom left. `place` is from the page's top
  /// left.
  package func inWindow(page: Int, _ place: CGPoint) -> CGPoint {
    let sheet = layout.sheets[page]
    let point = sheet.onDesk(CGPoint(x: place.x, y: sheet.size.height - place.y))
    return view.convert(asSeen(point), to: nil)
  }

  /// Where a place of the desk is seen, on the desk as it is laid out: somewhere else while the paper is still on its way
  /// there, or while a hand leads its size.
  package func asSeen(_ point: CGPoint) -> CGPoint {
    if let lead {
      return CGPoint(x: lead.larger * point.x + lead.shift.dx, y: lead.larger * point.y + lead.shift.dy)
    }
    let behind = behind
    return CGPoint(
      x: (1 + behind.scale) * point.x + behind.shift.dx, y: (1 + behind.scale) * point.y + behind.shift.dy)
  }

  /// Two fingers that rest on the trackpad hold the paper still. It goes on by itself only once they are lifted.
  public var isMoving: Bool { glider.isMoving || flight != nil || leader?.isLifted == true }
  package var currentLayout: DeskLayout { layout }
  package var scrolledTo: CGPoint { origin }
  package var typedCaret: CGRect? { overlay.caretFrame }
  /// What is lit because it was looked for, on the desk.
  package var foundAreas: [CGRect] { overlay.foundAreas }
  package var wordsAreMissing: Bool {
    model.packet.pages.contains { pageLayers[$0.id] != nil && model.texts.text(on: $0) == nil }
  }
  package func finishPictures() -> Bool { pictures.isComplete }
}
