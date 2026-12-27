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

  @Test("A wheel glides from step to step and ends where its steps add up to", arguments: Movement.allCases)
  func wheel(_ movement: Movement) async throws {
    try await Desk.work(.agreement, movement) { desk in
      var places: [CGFloat] = []
      for step in 1...6 {
        desk.hand.wheel(1)
        if movement == .still { #expect(desk.desk.scrolledTo.y == CGFloat(step) * 48 && !desk.desk.isMoving) }
        for _ in 0..<4 {
          desk.hand.settle(0.01)
          places.append(desk.desk.scrolledTo.y)
        }
      }
      desk.hand.wait { !desk.desk.isMoving }
      places.append(desk.desk.scrolledTo.y)
      #expect(desk.desk.scrolledTo.y == 288)
      #expect(places == places.sorted())
      #expect(movement == .still || Set(places).count > 10)
      // The other way, before it has come to rest.
      desk.hand.wheel(2)
      desk.hand.settle(0.05)
      desk.hand.wheel(-4)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.desk.scrolledTo.y == 192)
    }
  }

  @Test("A wheel that is turned quickly stays inside the document")
  func wheelEnds() async throws {
    try await Desk.work(.agreement) { desk in
      let layout = desk.desk.currentLayout
      let end = layout.size.height - layout.viewport.height
      for (steps, place) in [(Int32(40), end), (-40, 0)] {
        for _ in 0..<12 {
          desk.hand.wheel(steps)
          desk.hand.settle(0.01)
          #expect((0...end + 1).contains(desk.desk.scrolledTo.y))
        }
        desk.hand.wait { !desk.desk.isMoving }
        #expect(abs(desk.desk.scrolledTo.y - place) <= 1)
      }
    }
  }

  @Test("The pages scroll wherever the pointer rests on them, also at the foot of the window")
  func scrollingOverParts() async throws {
    try await Desk.work(.agreement) { desk in
      let window = desk.hand.window.frame
      let foot = CGPoint(x: 640, y: window.height - 45)
      for (index, place) in [CGPoint(x: 600, y: 400), CGPoint(x: 1150, y: 500), foot].enumerated() {
        let before = desk.desk.scrolledTo.y
        desk.hand.wheel(1, at: place)
        desk.hand.wait { !desk.desk.isMoving }
        #expect(desk.desk.scrolledTo.y == before + 48, "place \(index)")
        desk.hand.scroll(30, at: place)
        desk.hand.settle()
        #expect(desk.desk.scrolledTo.y == before + 78, "place \(index)")
      }
      let zoom = desk.desk.place.zoom
      desk.hand.pinch(by: 1.5, at: foot)
      #expect(abs(desk.desk.place.zoom - zoom * 1.5) < 0.05)
    }
  }

  @Test("Fingers on the trackpad take over from the wheel, and a push runs on and comes to rest")
  func pushing() async throws {
    try await Desk.work(.agreement) { desk in
      desk.hand.wheel(10)
      desk.hand.settle(0.03)
      desk.hand.swipe([10, 20, 30, 30, 20], runningOn: [18, 14, 10, 6, 3, 1])
      let rest = desk.desk.scrolledTo.y
      desk.hand.settle(0.4)
      #expect(desk.desk.scrolledTo.y == rest)
      #expect(rest > 100)
      desk.hand.swipe([40, 900, 900, 900], runningOn: [600, 400, 200, 80, 20])
      desk.hand.settle(1)
      let layout = desk.desk.currentLayout
      #expect(abs(desk.desk.scrolledTo.y - (layout.size.height - layout.viewport.height)) <= 1)
      #expect(desk.desk.place.scroll == desk.desk.scrolledTo.y - layout.paperTop)
    }
  }

  @Test("The arrows glide like the wheel, and quick presses add up", arguments: Movement.allCases)
  func arrows(_ movement: Movement) async throws {
    try await Desk.work(.agreement, movement) { desk in
      var places: [CGFloat] = []
      for step in 1...5 {
        desk.hand.press(.down)
        if movement == .still { #expect(desk.desk.scrolledTo.y == CGFloat(step) * 56 && !desk.desk.isMoving) }
        for _ in 0..<4 {
          desk.hand.settle(0.01)
          places.append(desk.desk.scrolledTo.y)
        }
      }
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.desk.scrolledTo.y == 280)
      #expect(places == places.sorted() && (movement == .still || Set(places).count > 10))
      desk.hand.press(.up)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.desk.scrolledTo.y == 224)
      // Space goes a window further each time, however quickly it is pressed.
      for _ in 0..<2 { desk.hand.key(" ", code: 49) }
      desk.hand.wait { !desk.desk.isMoving }
      let window = desk.desk.viewport.height - 80
      #expect(desk.desk.scrolledTo.y == 224 + window * 2)
    }
  }

  @Test("Every press of Zoom In is a step, however quickly they follow each other")
  func quickZoom() async throws {
    try await Desk.work(.agreement) { desk in
      desk.desk.setZoom(1)
      for _ in 0..<3 { desk.hand.command("+") }
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.desk.place.zoom == 2)
      desk.hand.command("-")
      desk.hand.command("-")
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.desk.place.zoom == 1.25)
      // Space right after it is a window and not a size.
      desk.hand.command("+")
      desk.hand.key(" ", code: 49)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.desk.place.zoom == 1.5)
      #expect(desk.desk.scrolledTo.y > 300 && desk.desk.scrolledTo.y < 1200)
    }
  }

  @Test(
    "Command and a wheel zooms in even steps that glide, with the paper under the pointer still",
    arguments: Movement.allCases)
  func wheelZoom(_ movement: Movement) async throws {
    try await Desk.work(.agreement, movement) { desk in
      desk.desk.setZoom(1)
      let place = desk.hand.onPage(0, 330, 400)
      var zooms: [Double] = []
      // However fast it is turned, and whatever macOS says about that.
      for steps in [Int32(-1), -1, -1, -4, -9, -1] {
        desk.hand.wheel(steps, flags: .command, at: place)
        #expect(movement == .moves || !desk.desk.isMoving)
        for _ in 0..<4 {
          desk.hand.settle(0.01)
          zooms.append(desk.desk.place.zoom)
        }
      }
      desk.hand.wait { !desk.desk.isMoving }
      #expect(abs(desk.desk.place.zoom - 2) < 0.001)
      // Six steps, and with Reduce Motion no size between them.
      #expect(zooms == zooms.sorted() && (movement == .still ? Set(zooms).count == 6 : Set(zooms).count > 12))
      #expect(desk.hand.onPage(0, 330, 400).isNear(place, within: 1.5))
      desk.hand.wheel(1, flags: .command, at: place)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(abs(desk.desk.place.zoom - 2 / pow(2, 1.0 / 6)) < 0.001)
    }
  }

  @Test(
    "A size from the bar glides like one from the menu bar, and dragging it follows the hand",
    arguments: Movement.allCases)
  func zoomFromTheBar(_ movement: Movement) async throws {
    try await Desk.work(.agreement, movement) { desk in
      let bar = try #require(desk.hand.frame(of: "Zoom"))
      let middle = CGPoint(x: bar.midX, y: bar.midY)
      desk.desk.show(.size(2))
      if movement == .still { #expect(desk.desk.place.zoom == 2 && !desk.desk.isMoving) }
      desk.hand.settle(0.03)
      if movement == .moves { #expect(desk.desk.place.zoom > 1.13 && desk.desk.place.zoom < 2) }
      desk.hand.wait { !desk.desk.isMoving }
      desk.hand.mouse(.leftMouseDown, middle)
      desk.hand.mouse(.leftMouseDragged, CGPoint(x: middle.x - 10, y: middle.y))
      desk.hand.mouse(.leftMouseDragged, CGPoint(x: middle.x - 100, y: middle.y))
      // The paper has that size with the next pictures. The number in the bar follows a hand 20 times a second.
      let laidOut = desk.desk.layoutChange
      desk.hand.settle(0.1)
      #expect(!desk.desk.isMoving && abs(Double(desk.desk.zoomNow) - 2 / sqrt(2)) < 0.01)
      #expect(desk.desk.layoutChange == laidOut, "the hand rests, and hasn't let go")
      desk.hand.mouse(.leftMouseUp, CGPoint(x: middle.x - 100, y: middle.y))
      desk.hand.wait { !desk.desk.leads }
      #expect(desk.desk.layoutChange == laidOut + 1 && abs(desk.desk.place.zoom - 2 / sqrt(2)) < 0.01)
    }
  }

  @Test("Escape while the number is dragged puts the pages back, before it is for anything else")
  func callingOffTheSize() async throws {
    try await Desk.report(8) { desk in
      let bar = try #require(desk.hand.frame(of: "Zoom"))
      @MainActor func place(_ x: CGFloat) -> CGPoint { CGPoint(x: bar.midX + x, y: bar.midY) }
      @MainActor func drag(to ways: [CGFloat]) {
        desk.hand.mouse(.leftMouseDown, place(0))
        for x in ways {
          desk.hand.mouse(.leftMouseDragged, place(x))
          desk.hand.settle(0.02)
        }
      }
      desk.hand.choose("Fit the Width")
      desk.hand.wait { !desk.desk.isMoving }
      desk.model.go(to: desk.pages[4].id)
      desk.hand.wait { !desk.desk.isMoving }
      desk.take("d")
      let (zoom, origin) = (desk.desk.place.zoom, desk.desk.scrolledTo)
      // Out to where the whole document lies in the window, and nothing keeps its place.
      let laidOut = desk.desk.layoutChange
      drag(to: [-10, -120, -320])
      desk.hand.settle(0.05)
      #expect(Double(desk.desk.zoomNow) < zoom / 2)
      desk.hand.press(.escape)
      #expect(desk.desk.place.zoom == zoom && desk.desk.scrolledTo == origin)
      #expect(desk.desk.layoutChange == laidOut, "it was never laid out any other way")
      desk.hand.mouse(.leftMouseDragged, place(200))
      desk.hand.mouse(.leftMouseUp, place(200))
      desk.hand.settle(0.3)
      #expect(desk.desk.place.zoom == zoom && desk.desk.scrolledTo == origin)
      #expect(desk.model.tool == .draw && desk.desk.fitted == .width)
      // The next one is as good as any, and comes back to its place by itself as well.
      drag(to: [-10, -320, -10])
      desk.hand.mouse(.leftMouseUp, place(-10))
      desk.hand.wait { !desk.desk.leads }
      #expect(desk.desk.place.zoom == zoom && abs(desk.desk.scrolledTo.y - origin.y) < 2)

      // It comes before the typing, too.
      desk.take("t")
      desk.hand.click(desk.hand.onPage(4, 250, 60))
      desk.hand.type("Keys")
      drag(to: [10, 60])
      desk.hand.press(.escape)
      desk.hand.mouse(.leftMouseUp, place(60))
      #expect(desk.desk.place.zoom == zoom && desk.model.typing != nil)
      desk.hand.press(.escape)
      #expect(desk.model.typing == nil)
    }
  }

  @Test("A size that was chosen arrives, whatever is done before it has", arguments: Movement.allCases)
  func sizeArrives(_ movement: Movement) async throws {
    try await Desk.report(6, movement) { desk in
      desk.desk.setZoom(1)
      desk.hand.key("+", code: 0, flags: .command)
      #expect(movement == .moves ? desk.desk.isMoving : desk.desk.place.zoom == 1.25 && !desk.desk.isMoving)
      desk.hand.press(.down, flags: .command)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.desk.place.zoom == 1.25 && desk.model.currentPage == desk.pages[1].id)
      desk.hand.command("+")
      desk.hand.command("r")
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.desk.place.zoom == 1.5 && desk.pages[1].turn.count == 1)
      desk.hand.choose("Fit the Width")
      desk.hand.press(.delete, flags: .command)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.desk.fitted == .width && desk.desk.place.zoom == desk.desk.zoom(by: .width))
    }
  }

  @Test("Scrolling while the pages change their size leaves them at the size that was chosen")
  func scrollingWhileZooming() async throws {
    try await Desk.work(.agreement) { desk in
      desk.desk.setZoom(2, isGentle: true)
      desk.hand.settle(0.04)
      desk.hand.wheel(1)
      // The desk is laid out at that size already, and the paper goes on coming to it.
      #expect(desk.desk.currentLayout.zoom == 2)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.desk.place.zoom == 2)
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
      #expect(desk.hand.wait { Double(desk.desk.zoomNow) > 2.4 })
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

  @Test("Fitting the page, its size and its place arrive together", arguments: Movement.allCases)
  func fittingThePage(_ movement: Movement) async throws {
    try await Desk.report(5, movement) { desk in
      // Where it is seen, also while the paper is still on its way to where the desk is laid out.
      @MainActor func middle() -> CGFloat {
        let laid = desk.desk.currentLayout.sheets[2].frame
        return desk.desk.asSeen(CGPoint(x: laid.midX, y: laid.midY)).y - desk.desk.scrolledTo.y
      }
      /// How far the middle of the page is from the middle of the window, whenever the paper was drawn.
      @MainActor func fit() -> [(zoom: Double, off: CGFloat)] {
        var seen: [(zoom: Double, off: CGFloat)] = []
        #expect(desk.hand.choose("Fit the Page"))
        repeat {
          seen.append((desk.desk.place.zoom, middle() - desk.desk.viewport.height / 2))
          desk.hand.settle(0.005)
        } while desk.desk.isMoving
        seen.append((desk.desk.place.zoom, middle() - desk.desk.viewport.height / 2))
        return seen
      }
      desk.desk.setZoom(2)
      let sheet = desk.desk.currentLayout.sheets[2].frame
      desk.hand.scroll(sheet.minY + sheet.height * 0.6 - desk.desk.scrolledTo.y)
      desk.hand.settle(0.3)
      #expect(desk.model.currentPage == desk.pages[2].id)
      let seen = fit()
      #expect(desk.model.currentPage == desk.pages[2].id, "the next command is about the page that is seen")
      let end = try #require(seen.last)
      #expect(abs(end.off) < 1 && desk.desk.fitted == .page)
      for (last, next) in zip(seen, seen.dropFirst()) {
        // Once it is nearly as large as it will be, it is nearly there.
        if abs(last.zoom / end.zoom - 1) < 0.02 { #expect(abs(next.off - last.off) < 30) }
      }
      #expect(movement == .moves || Set(seen.map(\.zoom)).count == 1, "it has its size at once")
      // If it has the size already, it glides to its place all the same.
      desk.hand.wheel(2)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(middle() < desk.desk.viewport.height / 2 - 90)
      let again = fit()
      #expect(movement == .still ? Set(again.map(\.off)).count == 1 : Set(again.map(\.off)).count > 4)
      #expect(abs(middle() - desk.desk.viewport.height / 2) < 1)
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
