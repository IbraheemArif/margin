import AppKit
import MarginCore

/// Selects letters of the text that is being typed, the way text is selected everywhere on a Mac: by
/// letters, after a double click by words, and after a triple click by paragraphs.
@MainActor
final class LetterGesture: PointerGesture {
  private unowned let desk: DeskController
  private let page: Page
  private let before: NSRange
  private let start: Int
  private let unit: NSSelectionGranularity
  /// This press went into the blank, and Escape leaves it again.
  private let opened: Bool

  init(_ desk: DeskController, at start: DeskPoint, clicks: Int = 1, opened: Bool = false) {
    self.desk = desk
    self.opened = opened
    page = start.page
    before = desk.typing.selected
    self.start =
      start.flags.contains(.shift)
      ? desk.typing.fixedEnd : desk.typing.letter(at: start.point)
    unit =
      switch clicks {
      case ...1: .selectByCharacter
      case 2: .selectByWord
      default: .selectByParagraph
      }
    move(to: start)
  }

  func move(to point: DeskPoint) {
    desk.typing.select(from: start, to: desk.typing.letter(at: point.on(page)), unit)
  }

  func end() {}
  func cancel() { if opened { desk.model.endTyping() } else { desk.typing.select(before) } }
}
