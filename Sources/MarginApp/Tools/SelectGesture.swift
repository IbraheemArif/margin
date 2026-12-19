import AppKit
import MarginCore

/// Selects words, the way text is selected everywhere on a Mac: letter by letter, after a double
/// click by words, and after a triple click by lines.
@MainActor
final class SelectGesture: PointerGesture {
  private enum Step { case letter, word, line }

  private unowned let desk: DeskController
  private let start: DeskPoint
  private let step: Step
  /// With Shift it goes on from what is selected already.
  private let before: WordSelection?

  init(_ desk: DeskController, at start: DeskPoint, clicks: Int) {
    self.desk = desk
    self.start = start
    step = clicks == 2 ? .word : clicks > 2 ? .line : .letter
    before = start.flags.contains(.shift) ? desk.model.wordSelection : nil
    move(to: start)
  }

  /// Goes by the page the pointer is on now, so a selection can reach over several.
  func move(to point: DeskPoint) {
    let texts = desk.model.texts
    texts.read(point.page)
    guard let here = letters(at: point),
      let (page, anchor) = before.map({ ($0.page, $0.anchor) })
        ?? letters(at: start).map({ (start.page.id, $0) })
    else { return }
    let pages = desk.model.packet
    let isAfter =
      point.page.id == page
      ? here.lowerBound >= anchor.lowerBound
      : pages.index(of: point.page.id) ?? 0 > pages.index(of: page) ?? 0
    desk.model.select(
      words: WordSelection(
        page: page, anchor: anchor,
        head: WordPlace(
          page: point.page.id, index: isAfter ? here.upperBound : here.lowerBound)))
  }

  /// Nil until the page was read.
  private func letters(at point: DeskPoint) -> Range<Int>? {
    guard let text = desk.model.texts.text(on: point.page) else { return nil }
    let index = text.index(at: point.point)
    return switch step {
    case .letter: index..<index
    case .word: text.word(around: index)
    case .line: text.line(around: index)
    }
  }

  func end() {}
  func cancel() { desk.model.select(words: nil) }
}
