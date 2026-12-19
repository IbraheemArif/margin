import AppKit
import MarginCore
import MarginUI

/// Puts the highlighter over words, from line to line and exactly as high as each line.
@MainActor
final class HighlightGesture: PointerGesture {
  private unowned let desk: DeskController
  private let page: Page
  private let text: PrintedText
  /// The word it began on, or beside.
  private let first: Range<Int>
  private let ink: Mark.Ink
  private let layer = InkLayer()
  private(set) var words: Highlight?

  init?(_ desk: DeskController, at start: DeskPoint) {
    guard let text = desk.model.texts.text(on: start.page),
      let first = text.wordToMark(at: start.point, except: start.page.blackAreas)
    else { return nil }
    self.desk = desk
    self.text = text
    self.first = first
    page = start.page
    ink = desk.model.inHand.draw.ink
    layer.strokeColor = nil
    layer.fillColor = ink.colour
    // As strong as the mark will be.
    layer.opacity = 0.4
    desk.pageLayers[page.id]?.live.addSublayer(layer)
    show(first)
  }

  func move(to point: DeskPoint) {
    let last = text.index(at: point.on(page))
    show(min(first.lowerBound, last)..<max(first.upperBound, last))
  }

  private func show(_ letters: Range<Int>) {
    words = text.highlight(of: text.wholeWords(around: letters), except: page.blackAreas)
    layer.show(words?.path ?? CGMutablePath(), on: page.size)
  }

  func end() {
    layer.removeFromSuperlayer()
    if let words { desk.model.highlight([(page.id, words)], ink) }
  }

  func cancel() { layer.removeFromSuperlayer() }
}

extension PrintedText {
  /// The word that the highlighter begins with: the one at a point, or the nearest one on the same
  /// line, because people begin a little before the first letter. Nil where nothing is written.
  func wordToMark(at point: CGPoint, except black: [CGRect]) -> Range<Int>? {
    if let word = word(at: point, within: 3, except: black) { return word }
    guard let near = word(at: point, within: 40, except: black),
      let line = highlight(of: near, except: black), let area = line.areas.first
    else { return nil }
    // Measured along the line, whichever way the page lies.
    let x = max(area.minX - point.x, point.x - area.maxX, 0)
    let y = max(area.minY - point.y, point.y - area.maxY, 0)
    let isBeside =
      line.turn.isOnItsSide ? x == 0 && y < area.width * 3 : y == 0 && x < area.height * 3
    return isBeside ? near : nil
  }
}
