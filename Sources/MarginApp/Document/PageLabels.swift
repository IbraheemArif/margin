import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// Words that stand on every page: its number, or one that lies pale across all of it.

extension DocumentModel {
  func beginLabels(_ kind: PageLabels.Kind) {
    beginLabels(PageLabels(kind, word: kind == .watermark ? Words.current.labels.usualWord : ""))
  }

  func beginLabels(_ labels: PageLabels) {
    guard sheet == nil else { return }
    leaveGrid()
    choose(nil)
    select(nil)
    self.labels = labels
  }

  /// - Parameter isEverywhere: On all pages, or only on the one in view.
  func putLabels(isEverywhere: Bool) {
    guard let labels, labels.saysSomething else { return }
    self.labels = nil
    let pages = isEverywhere ? packet.pages : packet.pages.filter { $0.id == currentPage }
    let count = packet.pages.count
    let gesture = Packet.Gesture()
    let word = labels.word.trimmingCharacters(in: .whitespacesAndNewlines)
    let style = pages.lazy.compactMap { self.texts.words(on: $0).usualStyle }.first
    let isDone = change { packet in
      for page in pages {
        let number = (packet.index(of: page.id) ?? 0) + 1
        let mark =
          switch labels.kind {
          case .watermark: Mark(.stamp(.across(page.size, word)), ink: .black)
          case .numbers: Self.number(labels, number, of: count, on: page, like: style)
          }
        try packet.add(mark, to: page.id, during: gesture)
      }
    }
    guard isDone else { return }
    let words = Words.current.labels
    sayDone(
      labels.kind == .numbers ? words.numbered(pages.count) : words.marked(pages.count), id: "labels", in: gesture)
  }

  private static func number(
    _ labels: PageLabels, _ number: Int, of count: Int, on page: Page, like style: PrintedStyle?
  ) -> Mark {
    let text = Words.current.labels.number(labels.style, number, count)
    let size = min(max(style?.size ?? 10, 8), 11)
    let look = PrintLook(font: style?.regular, colour: PaperColour(red: 60, green: 60, blue: 62))
    var mark = Mark(Mark.text(text, at: CGPoint(x: 100, y: 100), on: page, size: size, look: look).kind, ink: .black)
    let (edge, area) = (CGFloat(34), mark.frame)
    let x: CGFloat =
      switch labels.position {
      case .bottomLeft: edge
      case .bottomMiddle: (page.size.width - area.width) / 2
      case .bottomRight, .topRight: page.size.width - edge - area.width
      }
    let y = labels.position == .topRight ? page.size.height - edge + 6 - area.height : edge - 12
    mark = mark.moved(by: x - area.minX, y - area.minY)
    return mark
  }
}
