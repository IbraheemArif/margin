import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

extension WindowTests {
  // MARK: Scrolling

  @Test("The margin moves with the paper, in the same frame")
  func marginFollows() async throws {
    try await Desk.work(.form) { desk in
      let before = desk.desk.place.scroll
      desk.desk.scroll(to: CGPoint(x: 0, y: 40))
      #expect(desk.desk.place.scroll == before + 40)
      // Both are changed before the next picture is made.
      let margin = desk.desk.scrollView.subviews.first {
        String(describing: type(of: $0)).contains("MarginPart")
      }
      #expect(margin?.needsLayout == true)
    }
  }

  @Test("Two fingers scroll the pages, also over the margin")
  func scrolling() async throws {
    try await Desk.work(.agreement) { desk in
      desk.hand.scroll(200)
      desk.hand.settle()
      #expect(desk.desk.scrolledTo.y == 200)
      desk.hand.scroll(100, at: CGPoint(x: 1150, y: 500))
      desk.hand.settle()
      #expect(desk.desk.scrolledTo.y == 300)
      desk.hand.scroll(5000)
      desk.hand.settle(1)
      let layout = desk.desk.currentLayout
      #expect(desk.desk.scrolledTo.y <= layout.size.height - layout.viewport.height + 1)
      desk.hand.settle(0.3)
      #expect(desk.model.currentPage == desk.pages[2].id)
    }
  }

  // MARK: Zooming

  @Test("A pinch keeps the paper under the fingers")
  func pinch() async throws {
    try await Desk.work(.agreement) { desk in
      let place = desk.hand.onPage(0, 300, 400)
      desk.hand.pinch(by: 2.4, at: place)
      #expect(abs(desk.desk.place.zoom - 1.127 * 2.4) < 0.05)
      #expect(desk.hand.onPage(0, 300, 400).isNear(place, within: 1))
      desk.hand.waitUntilSharp()
      desk.hand.pinch(by: 0.75, at: place)
      #expect(desk.hand.onPage(0, 300, 400).isNear(place, within: 1.5))
    }
  }

  @Test("Beyond the largest size it goes back when the fingers let go")
  func overshoot() async throws {
    try await Desk.work(.agreement) { desk in
      desk.hand.pinch(by: 30, at: CGPoint(x: 600, y: 400))
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.desk.place.zoom == 8)
      desk.hand.pinch(by: 0.001, at: CGPoint(x: 600, y: 400))
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.desk.place.zoom == 0.25)
    }
  }

  @Test("Command and scrolling zooms round the pointer")
  func commandScroll() async throws {
    try await Desk.work(.agreement) { desk in
      let place = desk.hand.onPage(0, 330, 400)
      for _ in 0..<9 { desk.hand.scroll(-10, flags: .command, at: place) }
      #expect(desk.desk.place.zoom > 2.4)
      #expect(desk.hand.onPage(0, 330, 400).isNear(place, within: 1))
      #expect(desk.desk.scrolledTo.y >= 0)
    }
  }

  @Test("What was zoomed is drawn sharp again, also when only a part of the page can be seen")
  func sharpAgain() async throws {
    try await Desk.work(.agreement) { desk in
      for zoom in [0.3, 2.7, 8] {
        desk.desk.setZoom(zoom)
        #expect(desk.hand.wait(5) { desk.desk.isSharp })
      }
    }
  }

  @Test("Fitting the width and the page, and the size stays with the window")
  func fitting() async throws {
    try await Desk.work(.agreement) { desk in
      #expect(desk.hand.choose("Fit the Width"))
      desk.hand.wait { !desk.desk.isMoving }
      let layout = desk.desk.currentLayout
      #expect(abs(layout.paperWidth - (layout.viewport.width - Measure.margin - 24)) < 1)
      desk.hand.window.setContentSize(CGSize(width: 1100, height: 800))
      desk.hand.settle()
      let smaller = desk.desk.currentLayout
      #expect(abs(smaller.paperWidth - (smaller.viewport.width - Measure.margin - 24)) < 1)
      #expect(desk.hand.choose("Fit the Page"))
      desk.hand.wait { !desk.desk.isMoving }
      #expect(
        desk.desk.currentLayout.sheets[0].frame.height <= desk.desk.currentLayout.viewport.height)
      #expect(desk.hand.choose("Actual Size"))
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.desk.place.zoom == 1)
    }
  }

  // MARK: Keeping the place

  @Test("Another size of the window leaves the person where they were reading")
  func resizing() async throws {
    try await Desk.work(.agreement) { desk in
      desk.hand.scroll(480)
      desk.hand.settle(0.3)
      @MainActor func reading() -> (page: Page.ID, y: CGFloat)? {
        let height = desk.desk.currentLayout.viewport.height
        return desk.desk.anchor(at: CGPoint(x: 600, y: height / 3)).map { ($0.page, $0.point.y) }
      }
      let before = try #require(reading())
      desk.hand.window.setContentSize(CGSize(width: 980, height: 700))
      desk.hand.settle()
      let after = try #require(reading())
      #expect(after.page == before.page)
      #expect(abs(after.y - before.y) < 2)
    }
  }

  @Test("Taking out a page above leaves the one being read in its place")
  func pagesAbove() async throws {
    try await Desk.work(.agreement) { desk in
      let (first, third) = (desk.pages[0].id, desk.pages[2].id)
      desk.desk.reveal(third, nil, isGentle: false)
      desk.hand.scroll(60)
      desk.hand.settle(0.3)
      let before = desk.hand.onPage(2, 100, 300)
      desk.model.holdBack([first])
      #expect(desk.hand.onPage(1, 100, 300).isNear(before, within: 1))
      desk.hand.settle(0.8)
      desk.model.undo()
      #expect(desk.pages.count == 3)
    }
  }

  // MARK: Long documents

  @Test("Of a long document only what is near the window is kept drawn")
  func longDocument() async throws {
    try await Desk.work(.nothing) { desk in
      let file = try desk.files.add(Papers.report(300), named: "Report.pdf")
      #expect(desk.hand.open(file))
      for _ in 0..<60 {
        desk.hand.scroll(2_400)
        desk.hand.settle(0.005)
        #expect(desk.desk.pageLayers.count <= 8)
      }
      desk.hand.waitUntilSharp()
      #expect(desk.desk.isSharp)
    }
  }

  @Test("Nothing of a document stays in memory after its window is closed")
  func letGo() async throws {
    try await Desk.onRunLoop {
      weak var model: DocumentModel?
      weak var controller: DeskController?
      weak var window: DocumentWindowController?
      try autoreleasepool {
        let desk = try Desk(.agreement)
        (model, controller, window) = (desk.model, desk.desk, desk.hand.controller)
        desk.take("d")
        desk.hand.drag(from: desk.hand.onPage(0, 100, 100), to: desk.hand.onPage(0, 300, 150))
        desk.hand.settle(1)
        desk.close()
      }
      for _ in 0..<40 where model != nil || controller != nil || window != nil {
        autoreleasepool {
          _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.1))
        }
      }
      #expect(model == nil)
      #expect(controller == nil)
      #expect(window == nil)
    }
  }
}
