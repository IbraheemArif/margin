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
    // On a scan the blanks may not be found yet.
    if !backwards, model.waitForBlank() { return }
    model.endTyping()
    onLeave(backwards)
  }

  public func isAboveView(_ page: Page.ID, _ area: CGRect) -> Bool {
    guard let sheet = seenSheet(of: page) else {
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

  /// Tab was pressed before any blank was known, and this is typed for the first one. Any other key and every press mean
  /// something else, and then nothing of it is written. Returns true if nobody else shall see the event.
  func keepsForLater(_ event: NSEvent) -> Bool {
    switch event.type {
    case .leftMouseDown, .rightMouseDown, .otherMouseDown:
      model.forgetEarly()
      return false
    case .keyDown: break
    default: return false
    }
    let flags = event.modifierFlags.intersection([.command, .control])
    let isLetter =
      flags.isEmpty && event.specialKey == nil && event.keyCode != 53
      && event.characters?.contains { $0.isNewline || $0 == "\t" } != true
    guard model.early != nil else {
      // Whoever goes on typing after that was over has no use for the tools.
      guard model.isStillTypingEarly, isLetter else {
        model.typedEarly = .distantPast
        return false
      }
      model.typedEarly = .now
      return true
    }
    if isLetter {
      model.typeEarly(event.characters ?? "")
      return true
    }
    switch event.specialKey {
    case .delete, .backspace: if model.deleteEarly() { return true }
    case .tab, .carriageReturn, .enter, .newline:
      // The first Tab can be still down.
      if !event.isARepeat { model.early?.isLost = true }
      return true
    default: break
    }
    model.forgetEarly()
    return event.keyCode == 53
  }

  /// A line to sign or a question on the way is in hand, and somebody types on as if it were a blank. The letters go
  /// nowhere, and the space between two words never signs or ticks. Returns true if nobody else shall see the key.
  func isLostAtLine(_ event: NSEvent) -> Bool {
    guard event.type == .keyDown, model.sheet == nil, view.window?.firstResponder === view,
      event.modifierFlags.isDisjoint(with: [.command, .control]), event.specialKey == nil, event.keyCode != 53,
      let letters = event.characters, !letters.isEmpty,
      let place = model.activeBlank, let kind = model.blank(at: place)?.kind,
      kind == .signature || kind == .tick && model.goingThrough != nil
    else { return false }
    return model.takesLetters(letters, isLine: kind == .signature)
  }
}
