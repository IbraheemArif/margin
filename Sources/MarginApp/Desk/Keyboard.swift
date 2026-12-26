import AppKit
import MarginCore

// Where the keyboard is on the desk, and where it goes on to.

extension DeskController {
  /// What takes the keys here: the text being typed, or else the paper.
  var keyboard: NSView { typing.field ?? view }

  public func takeKeyboard() { view.window?.makeFirstResponder(keyboard) }

  /// The note in the margin is written, and its field goes away. The window would keep the keys then, and Escape, the
  /// arrows and the letters of the tools would do nothing. If the person has gone on to something else, they stay there.
  public func takeKeyboardFromMargin() {
    guard let field = view.window?.firstResponder as? NSText, field.isDescendant(of: scrollView),
      !field.isDescendant(of: view)
    else { return }
    takeKeyboard()
  }

  /// Tab goes to what waits next, and back one blank with Shift. When there is nothing to go to, the
  /// keyboard goes on to the next part of the window.
  func tab(backwards: Bool) {
    if model.hiding != nil {
      // Nothing else on the paper can be worked on until somebody has decided.
      if model.goToPrivatePlace(backwards: backwards) { return accessibility.sayPlaceInHand() }
      return onLeave(backwards)
    }
    // While going through it leaves the blank as it is, and goes on to the next that waits.
    if !backwards, model.goingThrough != nil, model.activeBlank != nil { return model.goOnThrough(using: false) }
    if backwards ? model.goBack() : model.goToNextWaiting() { return }
    model.endTyping()
    onLeave(backwards)
  }

  public func isAboveView(_ page: Page.ID, _ area: CGRect) -> Bool {
    guard let sheet = sheet(of: page) else {
      // With one page at a time the others have no place on the desk.
      let here = model.currentPage.flatMap { model.packet.index(of: $0) } ?? 0
      return model.packet.index(of: page) ?? 0 < here
    }
    return sheet.onDesk(area).midY < resting.y
  }

  /// A press on a box while somebody types in a blank on the way: the keys stay with the letters.
  func leavesKeys(_ event: NSEvent) -> Bool {
    guard model.goingThrough != nil, model.typing != nil, let point = point(event) else { return false }
    if case .tick = press(at: point, clicks: event.clickCount).click { return true }
    return false
  }
}
