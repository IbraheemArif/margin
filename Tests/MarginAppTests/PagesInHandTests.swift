import AppKit
import DeskKit
import MarginCore
import MarginUI
import SwiftUI
import Testing

@testable import MarginApp

// Which page is meant: the one that is in view, or the ones that were chosen.

extension WindowTests {
  // MARK: The page with the ring

  @Test("What is done to a page is done to the one in view, and not to one clicked long ago")
  func pageInView() async throws {
    try await Desk.report(10) { desk in
      desk.hand.click(Desk.small(2))
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.model.currentPage == desk.pages[2].id && desk.model.selectedPages.isEmpty)
      while desk.model.currentPage != desk.pages[6].id {
        desk.hand.wheel(6)
        desk.hand.wait { !desk.desk.isMoving }
        desk.hand.settle(0.1)
      }
      let ids = desk.pages.map(\.id)
      desk.hand.command("r")
      #expect(desk.pages.map { $0.turn.count } == [0, 0, 0, 0, 0, 0, 1, 0, 0, 0])
      desk.hand.press(.delete, flags: .command)
      #expect(desk.pages.map(\.id) == ids.filter { $0 != ids[6] })
    }
  }

  @Test("Pages are chosen with Shift, and a click on the paper or Escape lets go of them")
  func choosingPages() async throws {
    try await Desk.report(8) { desk in
      let ids = desk.pages.map(\.id)
      @MainActor func choose() {
        desk.hand.click(Desk.small(1))
        desk.hand.press(.down, flags: .shift)
        desk.hand.press(.down, flags: .shift)
        desk.hand.wait { !desk.desk.isMoving }
        #expect(desk.model.selectedPages == Set(ids[1...3]) && desk.model.chosenPages.count == 3)
      }
      choose()
      desk.hand.click(desk.hand.onPage(3, 300, 300))
      #expect(desk.model.selectedPages.isEmpty && desk.model.chosenPages == [ids[3]])
      choose()
      desk.take("d")
      desk.hand.press(.escape)
      #expect(desk.model.selectedPages.isEmpty && desk.model.tool == .draw, "one thing at a time")
      choose()
      // Beside the small pages, on the margin, on the toolbar and on the bar.
      for place in [(12, 300), (1150, 700), (42, 82), (1374, 26)] {
        choose()
        desk.hand.click(CGPoint(x: place.0, y: place.1))
        #expect(desk.model.selectedPages.isEmpty, "\(place)")
        if desk.model.sheet != nil { desk.hand.press(.escape) }
        desk.hand.settle(0.4)
      }
      desk.model.choose(nil)
      // Whoever scrolls or moves the window still has them.
      choose()
      desk.hand.wheel(2)
      desk.hand.click(CGPoint(x: 500, y: 26))
      #expect(desk.model.selectedPages.count == 3)
      choose()
      desk.hand.press(.delete)
      #expect(desk.pages.map(\.id) == [ids[0]] + ids[4...])
    }
  }

  @Test("When a page is taken out the next one has its place, so that Delete goes on from there")
  func takingOutOneAfterAnother() async throws {
    try await Desk.report(8) { desk in
      let ids = desk.pages.map(\.id)
      desk.hand.click(Desk.small(2))
      desk.hand.press(.delete)
      #expect(desk.model.currentPage == ids[3])
      desk.hand.press(.delete)
      #expect(desk.pages.map(\.id) == [ids[0], ids[1]] + ids[4...])
      #expect(desk.model.currentPage == ids[4])
      desk.hand.press(.down)
      #expect(desk.model.currentPage == ids[5])
      // The last one has none after it.
      desk.model.go(to: ids[7])
      desk.hand.choose("Leave Out Page")
      #expect(desk.model.currentPage == ids[6])
    }
  }

  @Test("A key that is held down a moment too long takes out one page")
  func heldKeys() async throws {
    try await Desk.report(8) { desk in
      desk.hand.press(.delete, flags: .command)
      for _ in 0..<5 { desk.hand.press(.delete, flags: .command, isHeld: true) }
      #expect(desk.pages.count == 7)
      desk.hand.click(Desk.small(2))
      desk.hand.press(.delete)
      for _ in 0..<5 { desk.hand.press(.delete, isHeld: true) }
      #expect(desk.pages.count == 6)
    }
  }

  /// What the menu of the small pages would show. Nothing may open a real one, so its items lie in a
  /// window that is never shown.
  @MainActor
  private func menu(of count: Int, _ desk: Desk) -> NSWindow {
    let host = NSHostingView(
      rootView: VStack { StripMenu(model: desk.model) { desk.pages.prefix(count).map(\.id) } }
        .frame(width: 300, height: 300))
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 300, height: 300), styleMask: .borderless,
      backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    desk.hand.settle(0.1)
    return window
  }

  @Test("A command says how many pages it is about, if it is more than the one in view")
  func countedCommands() async throws {
    try await Desk.report(6) { desk in
      @MainActor func title(_ action: Selector) -> String? {
        let item = desk.hand.menuItems.first { $0.action == action }
        _ = item.map(desk.hand.isEnabled)
        return item?.title
      }
      typealias Window = DocumentWindowController
      #expect(title(#selector(Window.holdBackPages(_:))) == "Leave Out Page")
      desk.model.select(pages: Set(desk.pages.prefix(3).map(\.id)))
      #expect(title(#selector(Window.holdBackPages(_:))) == "Leave Out 3 Pages")
      #expect(title(#selector(Window.turnRight(_:))) == "Turn 3 Pages Right")
      #expect(title(#selector(Window.savePages(_:))) == "Save 3 Pages as PDF…")
      // The menus under the pointer say the same.
      let chosen = self.menu(of: 3, desk)
      for name in [
        "Turn 3 Pages Right", "Turn 3 Pages Left", "Leave Out 3 Pages", "Save 3 Pages as PDF…",
      ] { #expect(Hand.frame(of: name, in: chosen) != nil, "\(name)") }
      let one = self.menu(of: 1, desk)
      for name in ["Turn Page Right", "Turn Page Left", "Leave Out Page", "Save Page as PDF…"] {
        #expect(Hand.frame(of: name, in: one) != nil, "\(name)")
      }
      #expect(
        desk.hand.menu(at: desk.hand.onPage(0, 300, 500))?.items.map(\.title).suffix(5)
          == ["Turn Page Right", "Turn Page Left", "Leave Out Page", "Delete Page", "Add Blank Page"])
      #expect(desk.model.packet.undoName == nil)
      desk.hand.press(.delete, flags: .command)
      #expect(desk.pages.count == 3 && desk.model.packet.undoName == "Leave Out Pages")
      #expect(title(#selector(Window.turnLeft(_:))) == "Turn Page Left")
    }
  }

  @Test("A page that was pushed out of sight by files hasn't the ring any more", arguments: [false, true])
  func pushedOutOfSight(isClicked: Bool) async throws {
    try await Desk.report(4) { desk in
      let ids = desk.pages.map(\.id)
      if isClicked { desk.hand.click(desk.hand.onPage(0, 20, 700)) }
      let photo = try desk.files.add(try #require(Papers.photo()), named: "Photo.jpg")
      #expect(desk.hand.hold([photo], over: desk.hand.onPage(0, 300, 200), drops: true))
      #expect(desk.hand.wait { desk.pages.count == 5 })
      desk.hand.settle(0.6)
      #expect(desk.desk.scrolledTo.y == 0 && desk.model.currentPage == desk.pages[0].id)
      desk.hand.command("r")
      #expect(desk.pages.map { $0.turn.count } == [1, 0, 0, 0, 0])
      desk.hand.press(.delete, flags: .command)
      #expect(desk.pages.map(\.id) == ids)
    }
  }

  @Test("Zooming to another page gives it the ring, with a wheel as with two fingers")
  func zoomingElsewhere() async throws {
    try await Desk.report(12) { desk in
      let ids = desk.pages.map(\.id)
      for isPinch in [false, true] {
        desk.model.go(to: ids[0])
        desk.hand.wait { !desk.desk.isMoving }
        desk.hand.click(desk.hand.onPage(0, 20, 300))
        #expect(desk.model.currentPage == ids[0])
        let middle = CGPoint(x: 600, y: 300)
        if isPinch {
          desk.hand.pinch(by: 0.22, at: middle)
        } else {
          for _ in 0..<13 { desk.hand.wheel(1, flags: .command, at: middle) }
        }
        desk.hand.wait { !desk.desk.isMoving }
        let place = desk.hand.onPage(2, 300, 400)
        #expect((60...800).contains(place.y))
        // Longer than a pause between two turns of the wheel.
        desk.hand.settle(0.5)
        if isPinch {
          desk.hand.pinch(by: 4.5, at: place)
        } else {
          for _ in 0..<13 { desk.hand.wheel(-1, flags: .command, at: place) }
        }
        desk.hand.wait { !desk.desk.isMoving }
        desk.hand.settle(0.3)
        #expect(desk.model.currentPage == ids[2] && desk.desk.margin.head.title == "Page 3 of 12")
      }
      desk.hand.press(.delete, flags: .command)
      #expect(desk.pages.map(\.id) == ids.filter { $0 != ids[2] })
    }
  }

  @Test("Whoever moves the page in view goes along with it, and stays if another one is moved")
  func movingThePageInView() async throws {
    try await Desk.report(5) { desk in
      let ids = desk.pages.map(\.id)
      for index in 1...2 {
        // Again before it has come to rest.
        desk.hand.press(.down, flags: [.command, .option])
        #expect(desk.pages[index].id == ids[0] && desk.model.currentPage == ids[0])
      }
      desk.hand.wait { !desk.desk.isMoving }
      desk.hand.settle(0.3)
      #expect(desk.pages.map(\.id) == [ids[1], ids[2], ids[0], ids[3], ids[4]])
      #expect(desk.model.currentPage == ids[0])
      let top = self.seen(desk.desk.currentLayout.sheets[2].frame.minY, desk)
      #expect((0...desk.desk.viewport.height - 100).contains(top))

      let before = desk.hand.onPage(2, 100, 100)
      desk.model.movePages([ids[4]], to: 0)
      desk.hand.settle(0.6)
      #expect(desk.hand.onPage(3, 100, 100).isNear(before, within: 1))
      #expect(desk.model.currentPage == ids[0])
    }
  }

  // MARK: Before the paper has come to rest

  @Test(
    "A command right after the wheel ends where it says, and the paper doesn't go back", arguments: Movement.allCases)
  func commandWhileGliding(_ movement: Movement) async throws {
    try await Desk.report(6, movement) { desk in
      let ids = desk.pages.map(\.id)
      desk.model.go(to: ids[1])
      desk.hand.wait { !desk.desk.isMoving }
      desk.hand.wheel(6)
      desk.hand.settle(0.03)
      #expect(desk.desk.isMoving == (movement == .moves) && desk.model.currentPage == ids[1])
      desk.hand.press(.delete, flags: .command)
      let place = desk.desk.scrolledTo
      let top = self.seen(desk.desk.currentLayout.sheets[1].frame.minY, desk)
      #expect((0...200).contains(top) && desk.model.currentPage == ids[2])
      desk.hand.settle(0.5)
      #expect(desk.desk.scrolledTo == place && desk.model.currentPage == ids[2])

      // What was left of the way isn't lost either.
      desk.hand.wheel(3)
      let goal = place.y + 3 * 48
      desk.hand.settle(0.03)
      #expect(movement == .still ? desk.desk.scrolledTo.y == goal : desk.desk.isMoving && desk.desk.scrolledTo.y < goal)
      desk.model.holdBack([ids[5]])
      #expect(desk.desk.scrolledTo.y == goal && !desk.desk.isMoving)
    }
  }

  @Test("The ring follows a wheel that goes on turning while files arrive", arguments: Movement.allCases)
  func filesWhileTurning(_ movement: Movement) async throws {
    try await Desk.report(8, movement) { desk in
      let first = desk.pages[0].id
      desk.hand.click(desk.hand.onPage(0, 20, 300))
      #expect(desk.hand.hold([desk.files.form], over: desk.hand.onPage(0, 300, 500), drops: true))
      var arrived: CGFloat?
      for _ in 0..<60 {
        desk.hand.wheel(2)
        desk.hand.settle(0.015)
        if arrived == nil, desk.pages.count == 9 { arrived = desk.desk.scrolledTo.y }
      }
      #expect(desk.desk.isMoving == (movement == .moves) && desk.desk.scrolledTo.y > (arrived ?? .infinity) + 900)
      #expect(desk.model.currentPage != first)
    }
  }

  @Test("Find and Undo end at the last place they went to, also if it was still in view", arguments: Movement.allCases)
  func thereAndBack(_ movement: Movement) async throws {
    try await Desk.report(6, movement) { desk in
      let area = CGRect(x: 100, y: 600, width: 80, height: 50)
      for page in [0, 2] { desk.model.add(.box(area), to: desk.pages[page].id) }
      // With no more than a moment between them.
      for _ in 0..<2 { desk.hand.key("z", code: 6, flags: .command) }
      #expect(desk.desk.isMoving == (movement == .moves) && !desk.model.packet.canUndo)
      desk.hand.wait { !desk.desk.isMoving }
      #expect((154...1002).contains(desk.hand.onPage(0, 100, 160).y))
      #expect(desk.model.currentPage == desk.pages[0].id)

      // The titles of two pages are further apart than the window is high.
      desk.hand.command("f")
      desk.hand.settle(0.4)
      desk.hand.type("part")
      #expect(desk.hand.wait { desk.model.foundPlaces.count == 6 })
      desk.hand.wait { !desk.desk.isMoving }
      desk.hand.key("g", code: 5, flags: .command)
      #expect(desk.desk.isMoving == (movement == .moves) && desk.model.find.result == .found(current: 2, total: 6))
      desk.hand.key("g", code: 5, flags: [.command, .shift])
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.model.find.result == .found(current: 1, total: 6))
      #expect((154...1002).contains(desk.hand.onPage(0, 100, 100).y))
      #expect(desk.model.currentPage == desk.pages[0].id)
    }
  }

  @Test("While the paper glides, what counts is where it will be", arguments: Movement.allCases)
  func undoWhileGliding(_ movement: Movement) async throws {
    try await Desk.report(4, movement) { desk in
      let (near, below) = (CGFloat(900), CGFloat(1060))
      let zoom = CGFloat(desk.desk.place.zoom)
      for (height, steps) in [(near, Int32(-3)), (below, 3)] {
        desk.scroll(1, 0, to: 300)
        let corner = desk.hand.onPage(1, 0, 0)
        let place = CGPoint(x: (638 - corner.x) / zoom, y: (height - corner.y) / zoom)
        let top = desk.pages[1].size.height - place.y
        desk.model.add(
          .box(CGRect(x: place.x - 30, y: top - 10, width: 60, height: 20)), to: desk.pages[1].id)
        desk.hand.wheel(steps)
        desk.hand.settle(0.03)
        #expect(desk.desk.isMoving == (movement == .moves))
        desk.hand.command("z")
        desk.hand.wait { !desk.desk.isMoving }
        #expect(desk.marks(1).isEmpty)
        let end = desk.hand.onPage(1, place.x, place.y).y
        // Either it would have gone out of sight, or it comes from there by itself.
        #expect(steps < 0 ? (154...1002).contains(end) : abs(end - (below - 144)) < 2, "\(end)")
      }
    }
  }

  @Test("The margin says which page is in view where nothing is to be filled in")
  func whereOneIs() async throws {
    try await Desk.report(5) { desk in
      #expect(desk.desk.margin.head.title == "Page 1 of 5")
      desk.model.go(to: desk.pages[3].id)
      #expect(desk.desk.margin.head.title == "Page 4 of 5")
      desk.hand.wait { !desk.desk.isMoving }
      desk.hand.scroll(-10_000)
      desk.hand.settle(0.3)
      #expect(desk.desk.margin.head.title == "Page 1 of 5")
      desk.hand.press(.down, flags: .command)
      #expect(desk.desk.margin.head.title == "Page 2 of 5")
    }
    try await Desk.work(.statement) { desk in
      desk.hand.settle(0.3)
      #expect(desk.desk.margin.head.title == "One page")
    }
  }

  @Test("Holding the keys for Hold Back never takes out pages somewhere else")
  func holdingTheKeys() async throws {
    try await Desk.report(12) { desk in
      let ids = desk.pages.map(\.id)
      let top = desk.desk.currentLayout.sheets[4].frame.minY
      desk.hand.scroll(top)
      desk.hand.settle(0.3)
      #expect(desk.model.currentPage == ids[4])
      for _ in 0..<4 { desk.hand.press(.delete, flags: .command) }
      #expect(desk.pages.map(\.id) == Array(ids[..<4] + ids[8...]))
    }
  }

  @Test("The page one works on is the one that is meant, also if another is nearer the middle")
  func pageWorkedOn() async throws {
    try await Desk.report(4) { desk in
      let ids = desk.pages.map(\.id)
      // The second page begins a little below the middle of the window.
      let top = desk.desk.currentLayout.sheets[1].frame.minY
      desk.hand.scroll(top - desk.desk.viewport.height * 0.6)
      desk.hand.settle(0.3)
      #expect(desk.model.currentPage == ids[0])
      let box = Mark.box(CGRect(x: 100, y: 640, width: 80, height: 50))
      desk.model.add(box, to: ids[1])
      desk.hand.click(desk.hand.onPage(1, 100, 130))
      #expect(desk.model.selectedMark == box.id && desk.model.currentPage == ids[1])
      desk.hand.command("c")
      desk.hand.command("v")
      #expect(desk.pages[1].marks.count == 2 && desk.pages[0].marks.isEmpty)
    }
  }

  @Test("At the end of the document the last page is the one in view, however short it is")
  func lastPage() async throws {
    try await Desk.report(5) { desk in
      desk.desk.setZoom(0.25)
      for (key, page) in [(NSEndFunctionKey, 4), (NSHomeFunctionKey, 0)] {
        desk.hand.key(String(UnicodeScalar(key).map(Character.init) ?? " "), code: 0)
        desk.hand.wait { !desk.desk.isMoving }
        desk.hand.settle(0.2)
        #expect(desk.model.currentPage == desk.pages[page].id)
      }
    }
  }

  @Test("Dragging the scroller goes to other pages like everything else that scrolls")
  func scroller() async throws {
    try await Desk.report(10) { desk in
      desk.hand.click(Desk.small(1))
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.model.currentPage == desk.pages[1].id)
      // The Mac follows the pointer by itself then, which it does only in front of the screen. This is
      // what it does with every step, and what it says before and after.
      let view = desk.desk.scrollView
      let places = [1, 3, 7].map { desk.desk.currentLayout.sheets[$0].frame.minY }
      NotificationCenter.default.post(
        name: NSScrollView.willStartLiveScrollNotification, object: view)
      for place in places {
        view.contentView.scroll(to: CGPoint(x: 0, y: place))
        view.reflectScrolledClipView(view.contentView)
        NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: view)
        desk.hand.settle(0.05)
      }
      desk.hand.settle(0.2)
      #expect(desk.model.currentPage == desk.pages[7].id)
      desk.hand.command("r")
      #expect(desk.pages[7].turn.count == 1 && desk.pages[1].turn.count == 0)
    }
  }

  @Test("With a mouse there is a scroller all the time, beside the margin and without moving it")
  func scrollerOfAMouse() async throws {
    try await Desk.work(.agreement) { desk in
      let view = desk.desk.scrollView
      #expect(DeskScrollView(NSView()).scrollerStyle == NSScroller.preferredScrollerStyle)
      view.scrollerStyle = .legacy
      desk.hand.settle()
      let bar = try #require(view.verticalScroller)
      #expect(!bar.isHidden && !view.hasHorizontalScroller)
      #expect(desk.desk.viewport.width == view.bounds.width - bar.frame.width)
      // Where the paper is wider than the window there is one at the foot as well, and the pages are
      // the size they were asked to be.
      desk.hand.command("0")
      // At the smallest of these everything is in view, and the bar keeps its place all the same.
      let width = desk.desk.viewport.width
      for zoom in [3.0, 1, 4, 0.5, 0.25] {
        desk.desk.setZoom(zoom)
        desk.hand.settle()
        #expect(desk.desk.place.zoom == zoom && view.hasHorizontalScroller == (zoom > 2))
        // Where the margin stands alone the bar stands beside the paper, and the margin at the edge of the window.
        let (edge, stands) = (desk.desk.place.marginLeft + Measure.margin, desk.desk.place.marginStands)
        #expect(desk.desk.viewport.width == (stands ? width - Measure.margin : width))
        #expect(stands == (zoom > 2) && (stands ? edge == view.bounds.width : edge <= width + 1))
      }
      for size in [CGSize(width: 900, height: 1200), CGSize(width: 1000, height: 600)] {
        desk.hand.window.setContentSize(size)
        desk.hand.choose("Fit the Width")
        desk.hand.wait { !desk.desk.isMoving }
        let layout = desk.desk.currentLayout
        #expect(abs(layout.paperWidth - (layout.viewport.width - Measure.margin - 24)) < 1)
        #expect(!view.hasHorizontalScroller)
      }
    }
  }

  @Test("The scroller of the small pages lies beside them, and they are in the same place without it")
  func scrollerOfTheSmallPages() async throws {
    try await Desk.report(20) { desk in
      @MainActor func list(in view: NSView?) -> NSScrollView? {
        if let list = view as? NSScrollView { return list }
        for part in view?.subviews ?? [] { if let list = list(in: part) { return list } }
        return nil
      }
      let stage = try #require(desk.hand.controller.stage)
      let list = try #require(list(in: stage.subviews.first(where: stage.isStrip)))
      for style in [NSScroller.Style.overlay, .legacy] {
        list.scrollerStyle = style
        desk.hand.settle(0.3)
        let page = try #require(desk.hand.frame(of: "Page 1"))
        let size = PagesSize.usual
        #expect(page.midX == size.strip / 2)
        // Also the ring round the page is whole. What answers to a press goes a little further.
        let edge = page.midX + size.thumb / 2 + Measure.focusDistance + Measure.focusWidth
        let bar = try #require(list.verticalScroller)
        let place = bar.convert(bar.bounds, to: nil)
        #expect(place.minX >= edge && place.maxX <= size.strip)
        let hit = desk.hand.window.contentView?.superview?.hitTest(
          CGPoint(x: place.midX, y: place.midY))
        if style == .legacy { #expect(hit === bar, "it can be taken hold of") }
      }
    }
  }

  // MARK: The size

  @Test("Turning a page leaves the size of all of them, and only a window without room for it makes them smaller")
  func sizeStays() async throws {
    try await Desk.work(.agreement) { desk in
      let zoom = desk.desk.place.zoom
      desk.hand.command("r")
      #expect(desk.pages[0].size.width == 792 && desk.desk.place.zoom == zoom)
      desk.hand.window.setContentSize(CGSize(width: 1300, height: 700))
      desk.hand.settle()
      #expect(desk.desk.place.zoom == zoom)
      desk.hand.window.setContentSize(CGSize(width: 1000, height: 700))
      desk.hand.settle()
      let narrow = desk.desk.place.zoom
      #expect(narrow < zoom)
      desk.hand.command("r")
      #expect(desk.desk.place.zoom == narrow)
      desk.hand.command("l")
      desk.hand.window.setContentSize(CGSize(width: 1300, height: 700))
      desk.hand.settle()
      #expect(desk.desk.place.zoom == zoom)
      desk.hand.window.setContentSize(CGSize(width: 1000, height: 700))
      desk.hand.settle()
      // Someone who asked for it has the pages in the size of the window, and a turn changes nothing.
      desk.hand.choose("Fit the Width")
      desk.hand.wait { !desk.desk.isMoving }
      let fitted = desk.desk.place.zoom
      desk.hand.command("l")
      #expect(fitted < zoom && desk.desk.place.zoom == fitted)
    }
  }

  @Test("With the bars of a mouse a turned page leaves the size of all of them as well")
  func sizeStaysWithAMouse() async throws {
    try await Desk.work(.agreement) { desk in
      let view = desk.desk.scrollView
      view.scrollerStyle = .legacy
      desk.hand.settle()
      desk.hand.choose("Fit the Width")
      desk.hand.wait { !desk.desk.isMoving }
      let fitted = desk.desk.place.zoom
      desk.hand.command("r")
      desk.hand.settle(0.5)
      // It is shown smaller, so nothing has to be scrolled to the side.
      #expect(desk.pages[0].size.width == 792 && !view.hasHorizontalScroller)
      #expect(desk.desk.place.zoom == fitted)
      desk.hand.command("l")
      desk.hand.settle(0.5)
      #expect(!view.hasHorizontalScroller && desk.desk.place.zoom == fitted)
      // The size of the window is another matter.
      desk.hand.window.setContentSize(CGSize(width: 1200, height: 800))
      desk.hand.settle()
      let layout = desk.desk.currentLayout
      #expect(abs(layout.paperWidth - (layout.viewport.width - Measure.margin - 24)) < 1)
    }
  }

  // MARK: Holding back and putting back

  @Test("Put Back Last puts back what was held back last, and shows where")
  func putBackLast() async throws {
    try await Desk.work(.agreement) { desk in
      let third = desk.pages[2].id
      desk.model.holdBack([third])
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 75, 675), to: desk.hand.onPage(0, 200, 675))
      #expect(desk.model.packet.heldBack.count == 2)
      desk.hand.press(.delete, flags: [.command, .shift])
      #expect(desk.marks().isEmpty && desk.pages.count == 2, "the number, and not the page")
      desk.hand.choose("Put Back Last")
      #expect(desk.pages.count == 3)
      #expect(!desk.hand.choose("Put Back Last"), "nothing is left")

      desk.model.add(.blackout(CGRect(x: 60, y: 60, width: 90, height: 20)), to: desk.pages[0].id)
      desk.model.add(.blackout(CGRect(x: 60, y: 60, width: 90, height: 20)), to: desk.pages[1].id)
      desk.model.go(to: desk.pages[0].id)
      desk.hand.wait { !desk.desk.isMoving }
      desk.hand.choose("Put Back Last")
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.marks(0).count == 1 && desk.marks(1).isEmpty)
      #expect(desk.model.currentPage == desk.pages[1].id, "one sees what is uncovered")
      let place = desk.hand.onPage(1, 60, 712)
      #expect((154...1002).contains(place.y))
    }
  }

  /// Where something in the document is in the window's paper, from its top.
  @MainActor
  private func seen(_ y: CGFloat, _ desk: Desk) -> CGFloat { y - desk.desk.scrolledTo.y }

  @Test(
    "When a page is held back the others glide from where they were seen, and put back it is in view",
    arguments: [2, 3], Movement.allCases)
  func makingRoom(_ number: Int, _ movement: Movement) async throws {
    try await Desk.report(4, movement) { desk in
      let ids = desk.pages.map(\.id)
      // Beside a report it is closed, and there is nothing to fly to.
      desk.model.switchMargin()
      desk.hand.settle(0.4)
      desk.hand.click(Desk.small(number))
      desk.hand.wait { !desk.desk.isMoving }
      let top = self.seen(desk.desk.currentLayout.sheets[number].frame.minY, desk)
      // Of the page beside it, which makes room.
      let beside = number < 3 ? number + 1 : number - 1
      let middle = self.seen(desk.desk.currentLayout.sheets[beside].frame.midY, desk)
      desk.hand.press(.delete)
      #expect(desk.model.heldPages.map(\.id) == [ids[number]])
      let paper = try #require(desk.desk.pageLayers[ids[beside]]?.paper)
      if let left = (paper.animation(forKey: "glide") as? CASpringAnimation)?.fromValue as? CGPoint {
        let from = paper.position.y + left.y
        #expect(movement == .moves && abs(self.seen(from, desk) - middle) < 1, "it glides from where it was seen")
      } else {
        #expect(number == 3 || movement == .still, "only the last one leaves the others in peace")
      }
      let sheets = desk.desk.currentLayout.sheets
      if number < 3 {
        // The next one has its place, whole from its top.
        let next = self.seen(sheets[number].frame.minY, desk)
        #expect(next >= top - 1 && next < top + 120)
      }
      desk.hand.settle(0.5)

      desk.model.putBack(ids[number])
      desk.hand.wait { !desk.desk.isMoving }
      let sheet = desk.desk.currentLayout.sheets[number].frame
      #expect((0...desk.desk.viewport.height - 90).contains(self.seen(sheet.minY, desk)))
      #expect(desk.pages.map(\.id) == ids)
    }
  }

  @Test("A page that is turned keeps its beginning where it was")
  func turningInPlace() async throws {
    try await Desk.report(5) { desk in
      desk.hand.click(Desk.small(2))
      desk.hand.wait { !desk.desk.isMoving }
      let top = self.seen(desk.desk.currentLayout.sheets[2].frame.minY, desk)
      for _ in 0..<4 {
        desk.hand.command("r")
        desk.hand.wait { !desk.desk.isMoving }
        #expect(abs(self.seen(desk.desk.currentLayout.sheets[2].frame.minY, desk) - top) < 1)
        #expect(desk.model.currentPage == desk.pages[2].id)
      }
    }
  }

  @Test("Undo turns a page back under the eyes of whoever is in the middle of it")
  func undoingInTheMiddle() async throws {
    try await Desk.report(5) { desk in
      let sheet = desk.desk.currentLayout.sheets[1].frame
      desk.hand.scroll(sheet.midY - 300)
      desk.hand.settle(0.3)
      #expect(desk.model.currentPage == desk.pages[1].id)
      let before = desk.desk.scrolledTo.y
      desk.hand.command("r")
      desk.hand.wait { !desk.desk.isMoving }
      let turned = desk.desk.scrolledTo.y
      desk.hand.command("z")
      desk.hand.settle(0.2)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(abs(desk.desk.scrolledTo.y - before) < 2, "\(desk.desk.scrolledTo.y), \(before)")
      desk.hand.command("z", .shift)
      desk.hand.settle(0.2)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(abs(desk.desk.scrolledTo.y - turned) < 2)
      desk.hand.command("z")

      // The same when a page that was moved goes back, and it can be seen all the while.
      let id = desk.pages[1].id
      #expect(desk.hand.choose("Move Page Down"))
      desk.hand.settle(0.5)
      desk.hand.wait { !desk.desk.isMoving }
      let top = self.seen(desk.desk.sheet(of: id)?.frame.minY ?? 0, desk)
      desk.hand.scroll(100)
      desk.hand.settle(0.3)
      desk.hand.command("z")
      desk.hand.settle(0.5)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.pages[1].id == id && desk.model.currentPage == id)
      #expect(abs(self.seen(desk.desk.sheet(of: id)?.frame.minY ?? 0, desk) - (top - 100)) < 2)
    }
  }

  @Test("Holding back the page one is in the middle of leads to the beginning of the next one")
  func leavingTheMiddle() async throws {
    try await Desk.report(5) { desk in
      desk.desk.setZoom(2.5)
      desk.hand.settle(0.2)
      // Far down on the second page, and to the side.
      let sheet = desk.desk.currentLayout.sheets[1].frame
      desk.desk.scroll(to: CGPoint(x: 140, y: sheet.midY))
      desk.hand.scroll(2)
      desk.hand.settle(0.2)
      #expect(desk.model.currentPage == desk.pages[1].id)
      desk.hand.press(.delete, flags: .command)
      let next = desk.desk.currentLayout.sheets[1].frame
      #expect((0...200).contains(self.seen(next.minY, desk)))
      #expect(desk.desk.scrolledTo.x == 140, "and not to the left edge")
    }
  }

  @Test("What was held back before the document was opened again is only put back where it lies")
  func putBackAfterOpening() async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      let engines = Engines.samples()
      let windows = Windows(engines: engines, person: Person(engines.keeper))
      let first = Hand(windows)
      first.open(files.agreement)
      first.model.holdBack([first.model.packet.pages[1].id])
      first.settle(0.2)
      first.close()
      first.settle(0.5)
      let second = Hand(windows)
      defer { second.close() }
      #expect(second.open(files.agreement) && second.model.packet.heldBack.count == 1)
      #expect(!second.choose("Put Back Last"), "nobody knows which was the last")
      second.model.holdBack([second.model.packet.pages[1].id])
      #expect(second.choose("Put Back Last") && second.model.packet.pages.count == 2)
    }
  }

  @Test("All pages at once can't be taken out, and the window says why")
  func takingOutEverything() async throws {
    try await Desk.report(3) { desk in
      desk.hand.click(Desk.small(0))
      desk.hand.command("a")
      #expect(desk.model.selectedPages.count == 3)
      desk.hand.press(.delete)
      #expect(desk.pages.count == 3)
      #expect(desk.model.message?.title == "One page has to stay, or there would be nothing to send.")
    }
  }

  // MARK: Files that can't be added

  @Test("Files that were chosen are shown where they went, and dropped ones move nothing")
  func goingToNewPages() async throws {
    try await Desk.report(4) { desk in
      let before = desk.desk.scrolledTo.y
      desk.model.insert([desk.files.form], at: 2)
      #expect(desk.hand.wait { desk.pages.count == 5 })
      desk.hand.settle(0.5)
      #expect(desk.desk.scrolledTo.y == before && desk.model.currentPage == desk.pages[0].id)
      desk.model.insert([desk.files.agreement], at: 3, goesThere: true)
      #expect(desk.hand.wait { desk.pages.count == 8 })
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.model.currentPage == desk.pages[3].id)
      let top = self.seen(desk.desk.currentLayout.sheets[3].frame.minY, desk)
      #expect((0...100).contains(top))
    }
  }

  @Test("Of several files that can't be added, each is named in one message")
  func refusedFiles() async throws {
    try await Desk.work(.agreement) { desk in
      let broken = try desk.files.add(Data("%PDF-1.4 no".utf8), named: "Broken.pdf")
      let letter = try desk.files.add(Data("Hello".utf8), named: "Letter.txt")
      let locked = try desk.files.add(
        Papers.locked(Papers.form(), password: "x"), named: "Locked.pdf")
      let files = [broken, desk.files.form, letter, locked, desk.files.invoice]
      var isDone = false
      let reading = desk.model.insert(files, at: 1)
      Task {
        await reading.value
        isDone = true
      }
      #expect(desk.hand.wait { isDone })
      #expect(desk.pages.count == 5)
      #expect(
        desk.model.message?.title
          == "“Broken”, “Letter” and “Locked” can’t be added.")
      let why = try #require(desk.model.message?.detail)
      #expect(why.contains("“Broken” and “Letter”: It’s damaged, or it isn’t a PDF or a picture."))
      #expect(why.contains("“Locked”: Open it by itself"))
      desk.hand.command("z")
      #expect(desk.pages.count == 3, "those that were are one step")
    }
  }
}

extension WindowTests {
  // MARK: The strip

  @Test("While a file takes a moment to be read, the window says that it is being added")
  func slowFile() async throws {
    try await Desk.work(.statement) { desk in
      // A pipe is read only as quickly as somebody writes into it.
      let pipe = desk.files.folder.appending(path: "Slow.pdf")
      #expect(mkfifo(pipe.path, 0o600) == 0)
      desk.model.insert([pipe], at: 1)
      #expect(desk.model.message == nil)
      #expect(desk.hand.wait(5) { desk.model.message?.title == "Adding “Slow”" })
      Thread.detachNewThread {
        for _ in 0..<2 {
          let end = FileHandle(forWritingAtPath: pipe.path)
          try? end?.write(contentsOf: Data("no file".utf8))
          try? end?.close()
          // Whoever reads it again has to have let go of it first.
          Thread.sleep(forTimeInterval: 0.3)
        }
      }
      #expect(desk.hand.wait(10) { desk.model.message?.title == "“Slow” can’t be added." })
      desk.model.insert([desk.files.invoice], at: 1)
      #expect(desk.hand.wait(10) { desk.pages.count == 2 })
    }
  }

  @Test("Files that are added say which one is being read, and Cancel adds none of them")
  func addingIsCalledOff() async throws {
    try await Desk.report(6) { desk in
      let (hand, model) = (desk.hand, desk.model)
      // A pipe is read only as quickly as somebody writes into it, and nobody does.
      let pipe = desk.files.folder.appending(path: "Part 10.pdf")
      #expect(mkfifo(pipe.path, 0o600) == 0)
      let first = desk.files.folder.appending(path: "Part 2.pdf")
      try FileManager.default.copyItem(at: desk.files.invoice, to: first)
      model.insert([pipe, first], at: 6)
      #expect(hand.wait(5) { model.message?.title == "Adding “Part 10”, 2 of 2" }, "\(model.message as Any)")
      #expect(model.message?.progress == 0.5)
      hand.settle(0.4)
      #expect(hand.press("Cancel"))
      hand.settle(0.4)
      #expect(desk.pages.count == 6 && model.message == nil)

      // Where nobody sees them it is said, and one can go there.
      model.insert([first], at: 6)
      #expect(hand.wait(10) { model.message?.title == "1 page added after page 6." }, "\(model.message as Any)")
      hand.settle(0.4)
      #expect(hand.press("Show"))
      #expect(hand.wait { model.currentPage == desk.pages[6].id })
      #expect(model.selectedPages.isEmpty, "nobody has chosen it")
    }
  }

  @Test("Of two that are added at once each has its own message and its own Cancel")
  func addingTwiceAtOnce() async throws {
    try await Desk.report(6) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let before = desk.pages.map(\.id)
      // Nobody writes into these pipes, so that both would be read for ever.
      let pipes = ["Slow", "Slower"].map { desk.files.folder.appending(path: $0 + ".pdf") }
      for pipe in pipes { #expect(mkfifo(pipe.path, 0o600) == 0) }
      model.insert([pipes[0]], at: 6)
      #expect(hand.wait(5) { model.message?.title == "Adding “Slow”" })

      // One that is there at once says so, and then the first one goes on being said.
      model.insert([desk.files.invoice], at: 6)
      #expect(hand.wait(10) { model.message?.title == "1 page added after page 6." }, "\(model.message as Any)")
      #expect(hand.wait(12) { model.message?.title == "Adding “Slow”" }, "\(model.message as Any)")

      model.insert([pipes[1]], at: 6)
      #expect(hand.wait(5) { model.message?.title == "Adding “Slower”" })
      hand.settle(0.4)
      #expect(hand.press("Cancel"))
      hand.settle(0.4)
      #expect(model.message?.title == "Adding “Slow”", "\(model.message as Any)")
      #expect(hand.press("Cancel"))
      hand.settle(0.4)
      #expect(model.message == nil && model.messages.all.isEmpty)
      #expect(desk.pages.count == 7 && Array(desk.pages.map(\.id).prefix(6)) == before)
    }
  }

  /// As on a slow Mac: the next key is there before the strip has gone where the last one sent it.
  @Test("The strip stays with a page that is moved faster than it can follow, and not once somebody has scrolled away")
  func movingFasterThanTheStrip() async throws {
    try await Desk.report(30) { desk in
      let first = desk.pages[0].id
      desk.hand.click(Desk.small(0))
      @MainActor func press(_ key: Hand.Key, times: Int) {
        for _ in 0..<times {
          desk.hand.press(key, flags: .option, rest: 0)
          desk.hand.window.contentView?.layoutSubtreeIfNeeded()
        }
      }
      press(.down, times: 12)
      #expect(desk.pages[12].id == first)
      desk.hand.wait(10) { desk.hand.frame(of: "Page 13") != nil }
      desk.hand.settle(0.8)
      let place = try #require(desk.hand.frame(of: "Page 13"))
      #expect(place.minY > 142 && place.maxY < 1012)
      // Somebody looks at other pages of the strip, and the page is moved from the paper meanwhile.
      desk.hand.scroll(-3_000, at: Desk.small(1))
      desk.hand.settle(0.5)
      #expect(desk.hand.frame(of: "Page 13") == nil && desk.hand.frame(of: "Page 1") != nil)
      desk.model.movePages([first], to: 20)
      desk.hand.settle(0.8)
      #expect(desk.pages.firstIndex { $0.id == first } ?? 0 > 12)
      #expect(desk.hand.frame(of: "Page 1") != nil && desk.hand.frame(of: "Page 13") == nil)
    }
  }

  @Test("A page that is moved with the keys stays in view in the strip")
  func movingWithKeys() async throws {
    try await Desk.report(20) { desk in
      let first = desk.pages[0].id
      desk.hand.click(Desk.small(0))
      for _ in 0..<9 { desk.hand.press(.down, flags: .option) }
      desk.hand.settle(0.8)
      #expect(desk.pages[9].id == first && desk.model.currentPage == first)
      desk.hand.wait(10) { desk.hand.frame(of: "Page 10") != nil }
      let place = try #require(desk.hand.frame(of: "Page 10"))
      #expect(place.minY > 142 && place.maxY < 1012)
    }
  }

  @Test("Carried pages stay in the hand over this window, and go to the Mac over any other")
  func carryingPagesOut() async throws {
    try await Desk.report(5) { desk in
      let carrier = try #require(desk.hand.controller.stage?.carrier)
      let window = desk.hand.window
      var handedOver: [[Page.ID]] = []
      carrier.windowUnder = {
        window.frame.contains($0) ? window.windowNumber : window.windowNumber + 1
      }
      carrier.onHandOver = { handedOver.append($0.map(\.id)) }
      // Out over the paper and back: it lands in the gap where it is let go.
      let ids = desk.pages.map(\.id)
      let way =
        [(66, 265), (66, 282), (120, 332), (300, 352), (300, 372), (90, 392), (66, 407)]
        .map { CGPoint(x: $0.0, y: $0.1) }
      desk.hand.drag(way, wait: 0.03)
      desk.hand.settle(0.8)
      #expect(desk.pages.map(\.id) == [ids[1], ids[0]] + ids[2...])
      #expect(handedOver.isEmpty)

      // To whatever lies beside, over or under the window, and only once for each drag. The bar is still
      // a part of the window.
      let order = desk.pages.map(\.id)
      let ways: [[(Double, Double)]] = [
        [(66, 222), (40, 232), (-30, 242), (-80, 252)],
        [(66, 202), (66, 162), (66, 30), (66, -20), (66, -90)],
        [(66, 222), (66, 602), (66, 992), (66, 1032), (66, 1092)],
      ]
      for (index, way) in ways.enumerated() {
        let way = [Desk.small(0)] + way.map { CGPoint(x: $0.0, y: $0.1) }
        desk.hand.drag(way, wait: 0.03)
        desk.hand.settle(0.8)
        #expect(handedOver == Array(repeating: [order[0]], count: index + 1), "way \(index)")
        #expect(desk.pages.map(\.id) == order)
      }
      // Finder takes several as well. The last one was held at the foot of the list, which went along.
      desk.hand.scroll(-1000, at: Desk.small(1))
      desk.hand.settle(0.3)
      desk.model.select(pages: Set(order[1...2]))
      desk.hand.drag([0, 16, 86].map { Desk.small(1) + CGPoint(x: 0, y: $0) } + [CGPoint(x: -40, y: 400)], wait: 0.03)
      #expect(handedOver.last == Array(order[1...2]))
    }
  }

  @Test("A page can be carried past a hundred others, also once the place it came from is far out of sight")
  func carryingFar() async throws {
    try await Desk.report(120, size: CGSize(width: 900, height: 702)) { desk in
      let first = desk.pages[0].id
      let from = Desk.small(0)
      desk.hand.mouse(.leftMouseDown, from)
      for y in stride(from: from.y, through: 632, by: 20) {
        desk.hand.mouse(.leftMouseDragged, CGPoint(x: from.x, y: y))
        desk.hand.settle(0.01)
      }
      desk.hand.mouse(.leftMouseDragged, CGPoint(x: from.x, y: 648))
      desk.hand.settle(5)
      let place = CGPoint(x: from.x, y: 402)
      desk.hand.mouse(.leftMouseDragged, place)
      desk.hand.settle(0.1)
      desk.hand.mouse(.leftMouseUp, place)
      desk.hand.settle(0.6)
      let index = try #require(desk.model.packet.index(of: first))
      #expect(index > 12, "\(index)")
      let seen = desk.hand.frame(of: "Page \(index + 1)")
      // In the gap that opened for it, which is less than one page away from the hand wherever the list stopped.
      #expect(seen.map { abs($0.midY - 402) < 155 } == true, "\(seen as Any)")
    }
  }

  @Test("Escape while a page is carried is for the page, and not for the tool in hand")
  func callingOffACarry() async throws {
    try await Desk.report(5) { desk in
      let ids = desk.pages.map(\.id)
      desk.take("d")
      desk.hand.mouse(.leftMouseDown, Desk.small(0))
      for y in [282.0, 352, 462, 542] {
        desk.hand.mouse(.leftMouseDragged, CGPoint(x: 66, y: y))
        desk.hand.settle(0.03)
      }
      desk.hand.press(.escape)
      desk.hand.mouse(.leftMouseUp, CGPoint(x: 66, y: 542))
      desk.hand.settle(0.8)
      #expect(desk.pages.map(\.id) == ids && desk.model.tool == .draw)
    }
  }

  @Test("A page that was let go of has its place at once, whatever is done next")
  func droppedAtOnce() async throws {
    try await Desk.report(5) { desk in
      let ids = desk.pages.map(\.id)
      // To under the next one.
      @MainActor func carry(_ page: Int) {
        let start = Desk.small(page)
        desk.hand.drag((0...18).map { start + CGPoint(x: 0, y: CGFloat($0) * 6) }, wait: 0.02)
      }
      carry(0)
      #expect(desk.pages.map(\.id) == [ids[1], ids[0], ids[2], ids[3], ids[4]])
      desk.hand.command("s", .shift)
      #expect(desk.hand.wait(20) { desk.model.copyToSend != nil })
      #expect(desk.model.copyToSend?.pages.map(\.id) == desk.pages.map(\.id))
      desk.hand.press(.escape)
      desk.hand.settle(0.5)

      // Another one that is picked up before the first has landed.
      carry(2)
      carry(0)
      desk.hand.settle(0.8)
      #expect(desk.pages.map(\.id) == [ids[0], ids[1], ids[3], ids[2], ids[4]])
      for _ in 0..<3 { desk.hand.command("z") }
      #expect(desk.pages.map(\.id) == ids)
    }
  }

  @Test("A page that is let go of under a sheet goes back, and the document stays as it is")
  func droppedUnderASheet() async throws {
    try await Desk.report(5) { desk in
      let ids = desk.pages.map(\.id)
      desk.hand.mouse(.leftMouseDown, Desk.small(0))
      for y in [282.0, 352, 462] {
        desk.hand.mouse(.leftMouseDragged, CGPoint(x: 66, y: y))
        desk.hand.settle(0.03)
      }
      desk.hand.command("s", .shift)
      desk.hand.mouse(.leftMouseUp, CGPoint(x: 66, y: 462))
      desk.hand.settle(0.6)
      #expect(desk.model.sheet != nil && desk.pages.map(\.id) == ids)
    }
  }
}
