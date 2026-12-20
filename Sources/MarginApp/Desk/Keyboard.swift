import AppKit

// Where the keyboard is on the desk, and where it goes on to.

extension DeskController {
  /// What takes the keys here: the text being typed, or else the paper.
  var keyboard: NSView { typing.field ?? view }

  public func takeKeyboard() { view.window?.makeFirstResponder(keyboard) }

  /// Tab goes to what waits next, and back one blank with Shift. When there is nothing to go to, the
  /// keyboard goes on to the next part of the window.
  func tab(backwards: Bool) {
    if model.hiding != nil {
      // Nothing else on the paper can be worked on until somebody has decided.
      if model.goToPrivatePlace(backwards: backwards) { return accessibility.sayPlaceInHand() }
      return onLeave(backwards)
    }
    // While going through it leaves the blank as it is, and goes on to the next proposal.
    if !backwards, model.goingThrough != nil, model.activeBlank != nil { return model.goOnThrough(using: false) }
    if backwards ? model.goBack() : model.goToNextWaiting() { return }
    model.endTyping()
    onLeave(backwards)
  }
}
