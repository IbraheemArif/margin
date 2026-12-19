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
  private let sheet: DeskLayout.Sheet
  private let start: DeskPoint
  private let words: [PageWord]
  private let first: Int?
  private let layer = StillLayer()
  private(set) var covers: [Cover] = []

  init(_ desk: DeskController, at start: DeskPoint, _ sheet: DeskLayout.Sheet, words: [PageWord]) {
    self.desk = desk
    self.start = start
    self.sheet = sheet
    self.words = words
    page = start.page
    let snaps = desk.model.options.blackOut == .words && !start.flags.contains(.option)
    first = snaps ? WordRange.word(at: start.point, in: words, within: 4) : nil
    layer.zPosition = 10_000
    desk.pageLayers[page.id]?.live.addSublayer(layer)
  }

  func move(to point: DeskPoint) {
    let end = point.on(sheet, page).point
    if let first {
      covers = WordRange.covers(from: first, to: end, in: words)
    } else {
      let area = CGRect(
        x: min(start.point.x, end.x), y: min(start.point.y, end.y),
        width: abs(end.x - start.point.x), height: abs(end.y - start.point.y)
      ).intersection(CGRect(origin: .zero, size: page.size))
      covers = area.isNull ? [] : [Cover(area: area, text: WordRange.text(under: area, in: words))]
    }
    show()
  }

  private func show() {
    layer.sublayers?.forEach { $0.removeFromSuperlayer() }
    for cover in covers {
      let black = StillLayer()
      black.backgroundColor = CGColor(gray: 0, alpha: 0.8)
      black.frame = CGRect(
        x: cover.area.minX, y: page.size.height - cover.area.maxY, width: cover.area.width,
        height: cover.area.height)
      layer.addSublayer(black)
    }
  }

  func end(at point: DeskPoint) {
    layer.removeFromSuperlayer()
    guard point.distance(to: start) > 3 else { return desk.click(at: start) }
    let real = covers.filter { $0.area.width > 1 && $0.area.height > 1 }
    desk.model.blackOut(real, on: page.id)
  }

  func cancel() { layer.removeFromSuperlayer() }
}

/// Whole words between two places on a page.
enum WordRange {
  /// The word at a point, or the nearest one if it is that near.
  static func word(at point: CGPoint, in words: [PageWord], within distance: CGFloat) -> Int? {
    let nearest = words.indices.min { away(words[$0], point) < away(words[$1], point) }
    return nearest.flatMap { away(words[$0], point) <= distance ? $0 : nil }
  }

  private static func away(_ word: PageWord, _ point: CGPoint) -> CGFloat {
    let area = word.area
    return hypot(
      max(area.minX - point.x, point.x - area.maxX, 0),
      max(area.minY - point.y, point.y - area.maxY, 0))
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
