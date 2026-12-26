import AppKit
import MarginCore
import MarginUI

/// Blacks out words, or a free part of the page.
///
/// What is shown while dragging is exactly what will go: the same areas. They look like the private places that will be
/// black, so that one can read what is under them until the hand lets go.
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
  /// The drag over words from the one that it began on or has reached first.
  private var drag: (first: Int, words: CoveringDrag)?
  private let layer = StillLayer()
  /// Where the hand is.
  private var place: CGPoint
  /// Points of the screen for one point of the page.
  private var scale: CGFloat
  /// Where the black is while the hand is there.
  private var areas: [CGRect] = []

  init(_ desk: DeskController, at start: DeskPoint) {
    self.desk = desk
    (self.start, place, scale) = (start.point, start.point, start.scale)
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
    (place, scale) = (end, point.scale)
    let area = CGRect(
      x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x),
      height: abs(end.y - start.y))
    // People begin beside a line as often as on its first word. As soon as the drag reaches words,
    // it is about words.
    if let first = first ?? (snaps ? WordRange.first(in: area, from: start, of: words) : nil) {
      if drag?.first != first { drag = CoveringDrag(from: first, on: start, among: words).map { (first, $0) } }
      areas = drag?.words.black(to: end) ?? []
    } else {
      drag = nil
      let free = area.intersection(CGRect(origin: .zero, size: page.size))
      areas = Self.isMeant(free, near: point.near) ? [free] : []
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
    for area in areas {
      let black = StillLayer()
      let isWhite = desk.model.inHand.cover == .paper
      black.backgroundColor = isWhite ? CGColor(gray: 1, alpha: 0.8) : Palette.shade.opacity(0.36).cgColor
      black.borderColor = isWhite ? CGColor(gray: 0.5, alpha: 0.7) : Palette.shade.opacity(0.95).cgColor
      // It lies inside, so it never touches the next word.
      black.borderWidth = isWhite ? 0.5 : 1.5 / max(scale, 0.01)
      black.frame = CGRect(
        x: area.minX, y: page.size.height - area.maxY, width: area.width, height: area.height)
      layer.addSublayer(black)
    }
  }

  /// What goes if the hand lets go now, with the words that are under it. While it moves nobody asks for these.
  var covers: [Cover] {
    drag?.words.covers(to: place)
      ?? areas.map { area in
        Cover(area: area, text: WordRange.text(under: area, with: page.blackoutAreas, in: words))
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
