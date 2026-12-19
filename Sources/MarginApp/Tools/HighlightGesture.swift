import AppKit
import MarginCore
import MarginUI

/// Puts the highlighter over words, from line to line and exactly as high as each line.
///
/// It begins on a word. Anywhere else, and with Option, the highlighter draws a free line.
@MainActor
final class HighlightGesture: PointerGesture {
  private unowned let desk: DeskController
  private let start: DeskPoint
  private let sheet: DeskLayout.Sheet
  private let text: PrintedText
  /// The word it began on.
  private let first: Range<Int>
  private let ink: Mark.Ink
  private let layer = InkLayer()
  private(set) var words: Highlight?

  init?(_ desk: DeskController, at start: DeskPoint, _ sheet: DeskLayout.Sheet) {
    guard !start.flags.contains(.option), let text = desk.model.texts.text(on: start.page),
      let first = text.word(at: start.point, within: 3, except: start.page.blackAreas)
    else { return nil }
    self.desk = desk
    self.start = start
    self.sheet = sheet
    self.text = text
    self.first = first
    ink = desk.model.options.draw.colour.ink
    layer.strokeColor = nil
    layer.fillColor = ink.colour
    // As strong as the mark will be.
    layer.opacity = 0.4
    desk.pageLayers[start.page.id]?.live.addSublayer(layer)
  }

  func move(to point: DeskPoint) {
    let last = text.index(at: point.on(sheet, start.page).point)
    let letters = text.wholeWords(
      around: min(first.lowerBound, last)..<max(first.upperBound, last))
    words = text.highlight(of: letters, except: start.page.blackAreas)
    layer.show(words?.path ?? CGPath(rect: .zero, transform: nil), on: start.page.size)
  }

  func end(at point: DeskPoint) {
    layer.removeFromSuperlayer()
    guard point.distance(to: start) > 3, let words else { return desk.click(at: start) }
    desk.model.add(Mark(.highlight(words), ink: ink), to: start.page.id)
  }

  func cancel() { layer.removeFromSuperlayer() }
}
