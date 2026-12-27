import AppKit
import DeskKit
import MarginCore
import PDFKit
import Testing

@testable import MarginApp
@testable import MarginUI

// Reading and nothing else: what moves, what stays, and where one is afterwards.

extension WindowTests {
  /// A window with empty pages of these sizes in it.
  private func withPages(_ sizes: [CGSize], _ work: @escaping @MainActor (Hand) throws -> Void) async throws {
    try await Desk.work(.nothing) { desk in
      let document = PDFDocument()
      for (index, size) in sizes.enumerated() {
        let page = PDFPage()
        page.setBounds(CGRect(origin: .zero, size: size), for: .mediaBox)
        document.insert(page, at: index)
      }
      let data = try #require(document.dataRepresentation())
      #expect(desk.hand.open(try desk.files.add(data, named: "Pages.pdf")))
      try work(desk.hand)
    }
  }

  private static let letter = CGSize(width: 612, height: 792)

  @Test("The magnifier stays under the pointer when the paper is scrolled or gets another size under it")
  func lensStays() async throws {
    try await withPages(Array(repeating: Self.letter, count: 4)) { hand in
      let desk = hand.desk
      let pointer = CGPoint(x: 600, y: 420)
      hand.choose("Magnifier")
      hand.mouse(.mouseMoved, pointer)
      let lens = try #require(desk.lens)
      @MainActor func isUnderPointer() -> Bool {
        let place = CGPoint(x: lens.layer.position.x - desk.origin.x, y: lens.layer.position.y - desk.origin.y)
        return !lens.layer.isHidden
          && place.isNear(CGPoint(x: pointer.x - PagesSize.usual.strip, y: pointer.y - hand.underBar), within: 1)
      }
      #expect(isUnderPointer())
      // macOS reports the real pointer, if that happens to lie over the window. It isn't the one of this hand.
      let real = try #require(
        NSEvent.enterExitEvent(
          with: .cursorUpdate, location: CGPoint(x: 300, y: 300), modifierFlags: [], timestamp: 0,
          windowNumber: hand.window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
      desk.view.cursorUpdate(with: real)
      #expect(isUnderPointer())
      let before = lens.area
      hand.scroll(150, at: pointer)
      hand.settle(0.2)
      #expect(isUnderPointer())
      #expect(lens.area.midY < before.midY - 40, "\(lens.area), not \(before)")
      hand.choose("Zoom In")
      hand.settle(0.5)
      #expect(isUnderPointer())
      // Two fingers lead the size there: the paper is only seen larger at first, and is laid out once they are lifted.
      // What is in the glass gets larger with it, and is what is seen under its middle all the way.
      let (zoom, wide) = (desk.zoomNow, lens.area.width)
      @MainActor func showsWhatIsUnderIt() -> Bool {
        let place = desk.currentLayout.sheets[0].onDesk(CGPoint(x: lens.area.midX, y: lens.area.midY))
        return desk.asSeen(place).isNear(lens.layer.position, within: 0.5)
      }
      #expect(showsWhatIsUnderIt())
      hand.magnify(.began, at: pointer)
      for _ in 0..<12 {
        hand.magnify(.changed, by: 0.05, at: pointer)
        hand.settle(0.01)
        #expect(isUnderPointer() && showsWhatIsUnderIt())
        #expect(abs(lens.area.width - wide * zoom / desk.zoomNow) < 0.5, "\(lens.area.width) at \(desk.zoomNow)")
      }
      hand.settle(0.06)
      #expect(desk.lead != nil && desk.zoomNow > zoom * 1.7)
      let area = lens.area
      hand.magnify(.ended, at: pointer)
      hand.settle(0.5)
      #expect(!desk.leads && desk.zoomNow > zoom * 1.7 && isUnderPointer() && showsWhatIsUnderIt())
      #expect(abs(lens.area.width - area.width) < 0.1 && abs(lens.area.midX - area.midX) < 0.5)
    }
  }

  @Test("After another way to look at the pages they are as large as before, at the same line")
  func sameLineAfterwards() async throws {
    try await withPages(Array(repeating: Self.letter, count: 8)) { hand in
      let desk = hand.desk
      desk.show(.size(1.5))
      hand.settle(0.5)
      hand.scroll(3_600)
      hand.settle(0.3)
      let (place, zoom) = (desk.origin, desk.place.zoom)
      for view in ["Two Pages Side by Side", "One Page at a Time"] {
        hand.choose(view)
        hand.settle(0.3)
        #expect(desk.place.zoom != zoom)
        hand.choose("One Page After Another")
        hand.settle(0.3)
        #expect(
          desk.place.zoom == zoom && desk.origin.isNear(place, within: 1), "\(view): \(desk.origin), not \(place)")
      }
      // From one to the next and then back it is still the same.
      hand.choose("Two Pages Side by Side")
      hand.choose("One Page at a Time")
      hand.choose("One Page After Another")
      hand.settle(0.3)
      #expect(desk.place.zoom == zoom && desk.origin.isNear(place, within: 1))
      // Whoever went on reading there is at the page they came to, and the size doesn't go with the window.
      hand.choose("One Page at a Time")
      hand.choose("Next Page")
      hand.settle(0.6)
      let page = hand.model.currentPage
      hand.choose("One Page After Another")
      hand.settle(0.3)
      #expect(hand.model.currentPage == page && desk.place.zoom == zoom)
      hand.window.setContentSize(CGSize(width: 1000, height: 700))
      hand.settle(0.3)
      #expect(desk.place.zoom == zoom && hand.model.currentPage == page)
    }
  }

  @Test("The way back after a link leads to the line it stands in")
  func backToTheLine() async throws {
    try await withPages(Array(repeating: Self.letter, count: 4)) { hand in
      let model = hand.model
      let page = model.packet.pages[0]
      hand.scroll(700)
      hand.settle(0.3)
      let before = hand.desk.origin
      // At the foot of the page, far from its top.
      model.follow(PageLink(area: CGRect(x: 100, y: 60, width: 200, height: 16), target: .page(2)), on: page)
      hand.settle(0.6)
      #expect(model.currentPage == model.packet.pages[2].id)
      model.messages.endShown(.action)
      hand.settle(0.6)
      #expect(model.currentPage == page.id && abs(hand.desk.origin.y - before.y) < 400 && hand.desk.origin.y > 300)
    }
  }

  @Test("A card stays under its sign when the window gets another size")
  func cardFollowsItsSign() async throws {
    try await Desk.work(.agreement) { desk in
      let hand = desk.hand
      hand.press("View")
      hand.settle(0.3)
      hand.window.setContentSize(CGSize(width: 1000, height: 700))
      hand.settle(0.4)
      let sign = try #require(hand.frame(of: "View"))
      let card = try #require(hand.controller.state.card)
      #expect(abs(card - sign.midX) < 1)
    }
  }

  @Test("A page that is very long or very wide is as large as others among all pages, and shows how it begins")
  func longAndWidePages() {
    #expect(PageShape.shown(12) == 2.4 && PageShape.shown(0.05) == 0.35 && PageShape.shown(1.3) == 1.3)
    let long = PageShape.whole(12, filling: CGSize(width: 78, height: 187))
    #expect(long == CGSize(width: 78, height: 936))
    let wide = PageShape.whole(0.125, filling: CGSize(width: 78, height: 27))
    #expect(wide == CGSize(width: 216, height: 27))
    // A hair's breadth isn't worth a blurred picture.
    let usual = CGSize(width: 78, height: 101)
    #expect(PageShape.whole(792.0 / 612, filling: usual) == usual)
    // The corners of its shadow never reach into each other.
    for side in [4.0, 40, 100, 164, 900] {
      let page = CGRect(x: 0, y: 0, width: side, height: 1_000)
      let shadow = PageShadow.layer()
      PageShadow.fit(shadow, around: page)
      let corner = shadow.contentsCenter.minX * PageShadow.side * 2 / shadow.contentsScale
      #expect(2 * corner <= PageShadow.frame(around: page).width + 0.5 && corner > 0, "\(side)")
    }
  }
}

extension WindowTests {
  @Test("What is asked of the document puts all pages away, and the keys go where they are meant to")
  func outOfAllPages() async throws {
    try await Desk.report(5) { desk in
      let (hand, model) = (desk.hand, desk.model)
      @MainActor func leaves(_ name: String, _ ask: () -> Void) {
        hand.command("3", .option)
        hand.settle(0.3)
        #expect(model.gridIsOpen && hand.controller.stage?.isInGrid == true, "\(name)")
        ask()
        hand.settle(0.3)
        #expect(!model.gridIsOpen, "\(name)")
      }
      leaves("Find") { hand.command("f") }
      #expect(desk.isInField)
      hand.press(.escape)
      hand.settle(0.2)
      #expect(desk.isOnPaper)
      leaves("Magnifier") { hand.choose("Magnifier") }
      #expect(desk.desk.lensIsOpen && desk.isOnPaper)
      hand.press(.escape)
      leaves("Contents") { hand.choose("Contents") }
      #expect(model.indexTab == .contents)
      hand.press(.escape)
      leaves("a size") { hand.command("+") }
      leaves("a tool") { hand.command("7") }
      #expect(model.tool == .draw)
      hand.press(.escape)
      leaves("Page Numbers") { hand.choose(Words.current.menus.pageNumbers) }
      #expect(model.labels != nil)
      hand.press(.escape)
      leaves("a page by its number") {
        hand.command("g", .option)
        hand.settle(0.3)
        hand.type("4")
        hand.press(.enter)
      }
      #expect(model.currentPage == desk.pages[3].id && desk.isOnPaper)
    }
  }

  @Test("A page that is deleted among all pages can be brought back there")
  func undoOverAllPages() async throws {
    try await Desk.report(5) { desk in
      let (hand, model) = (desk.hand, desk.model)
      hand.command("3", .option)
      hand.settle(0.3)
      model.delete(pages: [desk.pages[1].id])
      hand.settle(0.5)
      #expect(desk.pages.count == 4 && model.message == nil)
      #expect(hand.press("Undo") && desk.pages.count == 5 && model.gridIsOpen)
    }
  }

  @Test("The size stands in the bar again after someone has begun to type another one, however they leave that")
  func sizeIsBack() async throws {
    try await Desk.work(.agreement) { desk in
      let hand = desk.hand
      let before = desk.desk.place.zoom
      // Nobody is there to answer a real menu.
      MenuAnchor.onShow = { items in if case .choice(_, _, let type) = items.last { type() } }
      defer { MenuAnchor.onShow = nil }
      for leaves in [{ hand.press(.escape) }, { hand.press(.enter) }, { hand.click(CGPoint(x: 160, y: 500)) }] {
        hand.settle(NSEvent.doubleClickInterval)
        let number = try #require(hand.frame(of: "Zoom"))
        hand.click(CGPoint(x: number.midX, y: number.midY))
        hand.settle(0.3)
        #expect(desk.isInField)
        hand.type("77")
        leaves()
        hand.settle(0.5)
        #expect(hand.window.contentView?.firstField == nil && desk.isOnPaper)
      }
      #expect(before != 0.77 && desk.desk.place.zoom == 0.77)
    }
  }

  @Test("The document makes room for the tabs of the Mac when they come, and takes it back when they go")
  func roomForTabs() async throws {
    try await Desk.work(.agreement) { desk in
      let hand = desk.hand
      let height = desk.desk.scrollView.frame.height
      let other = Hand(engines: desk.engines)
      hand.window.addTabbedWindow(other.window, ordered: .above)
      hand.window.tabGroup?.selectedWindow = hand.window
      #expect(hand.window.tabGroup?.isTabBarVisible == true)
      #expect(hand.wait(2) { desk.desk.scrollView.frame.height < height - 20 })
      other.close()
      #expect(hand.wait(2) { desk.desk.scrollView.frame.height == height })
    }
  }
}
