import AppKit
import MarginCore
import MarginUI

/// Blacks out words, or a free part of the page.
///
/// What is shown while dragging is exactly what will go: the same areas, as black as they will be,
/// with only a trace of what is under them.
@MainActor
final class CoverGesture: PointerGesture {
  private unowned let desk: DeskController
  private let page: Page
  private let start: CGPoint
  /// The print, and what was typed here.
  private let words: [PageWord]
  /// Nil for a free area, whatever is written there.
  private let snaps: Bool
  /// The word it began on.
  private let first: Int?
  private let layer = StillLayer()
  private(set) var covers: [Cover] = []

  init(_ desk: DeskController, at start: DeskPoint) {
    self.desk = desk
    self.start = start.point
    page = start.page
    words = page.words(among: desk.model.texts.words(on: page))
    snaps = desk.coversWords(start)
    first = snaps ? WordRange.word(at: start.point, in: words, within: WordRange.near) : nil
    layer.zPosition = 10_000
    desk.pageLayers[page.id]?.live.addSublayer(layer)
    move(to: start)
  }

  func move(to point: DeskPoint) {
    let end = point.on(page)
    let area = CGRect(
      x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x),
      height: abs(end.y - start.y))
    // People begin beside a line as often as on its first word. As soon as the drag reaches words,
    // it is about words.
    let first = first ?? (snaps ? WordRange.first(in: area, from: start, of: words) : nil)
    if let first {
      covers = WordRange.covers(from: first, on: start, to: end, in: words)
    } else {
      let free = area.intersection(CGRect(origin: .zero, size: page.size))
      covers =
        Self.isMeant(free, near: point.near)
        ? [Cover(area: free, text: WordRange.text(under: free, in: words))] : []
    }
    show()
  }

  /// A slip of the hand leaves a speck that nobody sees, and makes the whole copy one of pictures.
  /// But a thin bar over small print is meant.
  private static func isMeant(_ area: CGRect, near: (CGFloat) -> CGFloat) -> Bool {
    !area.isNull && min(area.width, area.height) >= near(2)
      && max(area.width, area.height) >= near(6)
  }

  private func show() {
    layer.sublayers?.forEach { $0.removeFromSuperlayer() }
    for cover in covers {
      let black = StillLayer()
      let isWhite = desk.model.inHand.cover == .paper
      black.backgroundColor = CGColor(gray: isWhite ? 1 : 0, alpha: 0.8)
      black.borderColor = CGColor(gray: 0.5, alpha: 0.7)
      black.borderWidth = isWhite ? 0.5 : 0
      black.frame = CGRect(
        x: cover.area.minX, y: page.size.height - cover.area.maxY, width: cover.area.width,
        height: cover.area.height)
      layer.addSublayer(black)
    }
  }

  func end() {
    layer.removeFromSuperlayer()
    desk.model.blackOut(covers, on: page.id)
  }

  func cancel() { layer.removeFromSuperlayer() }
}

extension DeskController {
  /// Whether Black out takes whole words when it begins here.
  func coversWords(_ point: DeskPoint) -> Bool {
    model.inHand.blackOut == .words && !point.flags.contains(.option)
  }
}
