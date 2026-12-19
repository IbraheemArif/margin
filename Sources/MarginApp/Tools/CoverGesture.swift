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
    words = desk.model.texts.words(on: page)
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
      covers = WordRange.covers(from: first, to: end, in: words)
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

/// Whole words between two places on a page.
enum WordRange {
  /// How near a word is meant, in points of the page.
  static let near: CGFloat = 4

  /// Of the words that a drag has reached, the one nearest to where it began.
  static func first(in area: CGRect, from start: CGPoint, of words: [PageWord]) -> Int? {
    let area = area.insetBy(dx: -0.5, dy: -0.5)
    return words.indices.filter { index in
      // A PDF says that words are higher than their letters.
      let word = words[index].area
      return word.insetBy(dx: 0, dy: word.height * 0.2).intersects(area)
    }.min { words[$0].area.distance(to: start) < words[$1].area.distance(to: start) }
  }

  /// The word at a point, or the nearest one if it is that near.
  static func word(at point: CGPoint, in words: [PageWord], within distance: CGFloat) -> Int? {
    let nearest = words.indices.min {
      words[$0].area.distance(to: point) < words[$1].area.distance(to: point)
    }
    return nearest.flatMap { words[$0].area.distance(to: point) <= distance ? $0 : nil }
  }

  /// Everything from one word to the one nearest to `end`, the way a text is selected.
  static func covers(from first: Int, to end: CGPoint, in words: [PageWord]) -> [Cover] {
    guard words.indices.contains(first) else { return [] }
    // The line is chosen first. Otherwise a longer line above or below would draw the end to it.
    // Of two lines at the same height, in two columns, it is the one the pointer is in.
    let lines = Dictionary(grouping: words.indices, by: { words[$0].line }).values.map { line in
      (line: line, area: line.reduce(CGRect.null) { $0.union(words[$1].area) })
    }
    let line = lines.min { a, b in
      let (up, down) = (height(a.area, end.y), height(b.area, end.y))
      return up == down ? across(a.area, end.x) < across(b.area, end.x) : up < down
    }
    guard let line = line?.line,
      let last = line.min(by: { across(words[$0].area, end.x) < across(words[$1].area, end.x) })
    else { return [] }
    let chosen = Array(words[min(first, last)...max(first, last)])
    return Dictionary(grouping: chosen, by: \.line).sorted { $0.key < $1.key }.map { _, words in
      Cover.over(
        words.reduce(CGRect.null) { $0.union($1.area) },
        text: words.map(\.text).joined(separator: " "))
    }
  }

  private static func height(_ area: CGRect, _ y: CGFloat) -> CGFloat {
    max(area.minY - y, y - area.maxY, 0)
  }

  private static func across(_ area: CGRect, _ x: CGFloat) -> CGFloat {
    max(area.minX - x, x - area.maxX, 0)
  }

  /// The words a free area covers for the most part.
  static func text(under area: CGRect, in words: [PageWord]) -> String? {
    let covered = words.filter { word in
      let part = word.area.intersection(area)
      return !part.isNull && part.width * part.height > word.area.width * word.area.height * 0.4
    }
    return covered.isEmpty ? nil : covered.map(\.text).joined(separator: " ")
  }
}
