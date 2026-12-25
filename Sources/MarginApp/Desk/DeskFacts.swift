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
    return view.convert(point, to: nil)
  }

  public var isMoving: Bool { glider.isMoving || flight != nil || layoutFlight != nil }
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
