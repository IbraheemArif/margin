import AppKit

// Where the keyboard is on the desk, and where it goes on to.

extension DeskController {
  /// What takes the keys here: the text being typed, or else the paper.
  var keyboard: NSView { typing.field ?? view }

  /// Tab goes from blank to blank as long as something waits. When nothing does, it goes on to the
  /// next part of the window: at once, or after the last blank for someone who is in one.
  func goOn(backwards: Bool = false) {
    let blanks = model.allBlanks.map(\.place)
    let isAtEnd = model.activeBlank.map { $0 == (backwards ? blanks.first : blanks.last) } ?? true
    guard isAtEnd, !model.somethingElseWaits else {
      return model.goToNextBlank(backwards: backwards)
    }
    model.endTyping()
    onLeave(backwards)
  }
}
