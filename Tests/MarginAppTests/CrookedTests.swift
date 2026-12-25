import AppKit
import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

// Scans that lie crooked: their note stays in view with them.

extension WindowTests {
  @Test(
    "The note of a crooked page is in view as long as its upper half is, at any size, and isn't counted as above or below",
    arguments: [
      CGSize(width: 1_280, height: 700), CGSize(width: 900, height: 600), CGSize(width: 1_800, height: 1_050),
    ]
  )
  func crookedNoteStaysInView(window: CGSize) async throws {
    try await Desk.report(4) { desk in
      let (hand, model) = (desk.hand, desk.model)
      hand.window.setContentSize(window)
      for page in desk.pages { model.texts.read(page) }
      try #require(hand.wait(30) { desk.pages.allSatisfy(model.texts.isRead) })
      // The second one, because the first begins beside the head of the margin.
      let page = desk.pages[1]
      model.crooked[page.id] = page.look
      hand.settle(0.6)
      let words = Words.current
      let counts = [
        words.margin.above(1), words.margin.below(1), words.pages.liesCrooked + ", " + words.margin.further("page 2"),
      ]
      var looks = 0
      for zoom in [0.25, 0.5, 1, 3, 8] {
        desk.desk.setZoom(zoom)
        hand.settle(0.3)
        for down in stride(from: 0.0, through: 0.48, by: 0.24) {
          for under in [30.0, 200] {
            desk.scroll(1, down * page.size.height, to: hand.onPage(0, 0, 0).y + desk.desk.place.scroll + under)
            hand.settle(0.15)
            // Beside the end of the document the page can't come up there, and another one is looked at.
            let middle = hand.onPage(1, 0, page.size.height / 2).y
            let top = hand.onPage(0, 0, 0).y + desk.desk.place.scroll + desk.desk.place.paperTop
            guard model.currentPage == page.id, middle > top else { continue }
            looks += 1
            let place = "at \(zoom), \(down) of the page, \(under) under the bar"
            let margin = desk.desk.margin
            let head = MarginColumn.highest(
              under: margin.head, width: desk.desk.place.marginWidth, textScale: margin.textScale)
            guard let button = hand.frame(of: words.pages.straighten) else {
              Issue.record("nothing to press \(place)")
              continue
            }
            // A small button answers two points around itself.
            #expect(button.minY >= top + head - 2, "under the head \(place)")
            #expect(button.maxY <= window.height - Measure.marginFoot, "under the foot \(place)")
            for count in counts { #expect(hand.frame(of: count) == nil, "\(count) \(place)") }
          }
        }
      }
      #expect(looks >= 18, "\(looks)")
    }
  }
}
