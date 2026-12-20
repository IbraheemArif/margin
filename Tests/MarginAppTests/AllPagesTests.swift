import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

// All pages at a glance, with the keys and by name.
extension WindowTests {
  @Test("All pages are worked with the keys: going, choosing a row, and Return goes to one")
  func allPagesByKeyboard() async throws {
    try await Desk.report(14) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let pages = desk.pages.map(\.id)
      let stage = try #require(hand.controller.stage)
      let top = desk.desk.origin
      hand.command("3", .option)
      hand.settle(0.4)
      #expect(model.gridIsOpen && stage.isInGrid && model.gridHand.page == pages[0] && !model.gridHand.isSeen)
      hand.press(.right)
      #expect(model.gridHand.page == pages[1] && model.gridHand.isSeen && model.currentPage == pages[0])
      // Down leads to the page that lies right under it.
      let start = try #require(hand.frame(of: "Page 2"))
      hand.press(.down)
      let under = try #require(model.gridHand.page.flatMap { pages.firstIndex(of: $0) })
      let place = try #require(hand.frame(of: "Page \(under + 1)"))
      #expect(abs(place.midX - start.midX) < 1 && place.minY > start.minY + 50, "\(under)")
      hand.press(.up)
      #expect(model.gridHand.page == pages[1])
      hand.press(.up)
      #expect(model.gridHand.page == pages[1], "there is nothing over it")
      hand.press(.home)
      hand.press(.left)
      #expect(model.gridHand.page == pages[0])

      // Space chooses, an arrow with Shift a whole row, and without it nothing that is chosen is let go of.
      hand.key(" ", code: 49)
      #expect(model.selectedPages == [pages[0]])
      hand.key(" ", code: 49, isHeld: true)
      hand.press(.right)
      hand.press(.right)
      hand.key(" ", code: 49)
      #expect(model.selectedPages == [pages[0], pages[2]] && model.chosenPages == [pages[0], pages[2]])
      hand.press(.right, flags: .shift)
      hand.press(.right, flags: .shift)
      #expect(model.selectedPages == Set(pages[2...4]) && model.gridHand.page == pages[4])
      hand.key(" ", code: 49)
      #expect(model.selectedPages == Set(pages[2...3]))
      hand.command("a")
      #expect(model.selectedPages.count == 14 && !model.hasSelectedWords)

      // Nothing under them has heard of any of it.
      for key in ["b", "`", "n"] { hand.type(key) }
      hand.press(.pageDown)
      #expect(model.tool == nil && !desk.desk.lensIsOpen && desk.desk.origin == top && model.remark == nil)
      hand.press(.tab)
      #expect(stage.isInGrid || NSApplication.shared.isFullKeyboardAccessEnabled && !desk.isOnPaper)
      model.select(pages: [])
      stage.window?.makeFirstResponder(stage.gridKeys)
      hand.press(.enter)
      hand.settle(0.6)
      #expect(!model.gridIsOpen && model.currentPage == pages[4] && desk.isOnPaper)
    }
  }

  @Test("Among all pages the keys move pages and hold them back, one for each press, and Escape goes back")
  func movingAmongAllPages() async throws {
    try await Desk.report(8) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let pages = desk.pages.map(\.id)
      let stage = try #require(hand.controller.stage)
      hand.click(Desk.small(1))
      hand.wait { !desk.desk.isMoving }
      #expect(desk.isInStrip)
      hand.command("3", .option)
      hand.settle(0.4)
      #expect(stage.isInGrid && model.gridHand.page == pages[1])
      hand.press(.right, flags: .option)
      #expect(desk.pages.map(\.id) == [pages[0], pages[2], pages[1]] + pages[3...])
      hand.press(.left, flags: .option)
      #expect(desk.pages.map(\.id) == pages)
      hand.press(.right)
      // A command of the menu bar is about the same page as the keys.
      hand.command("r")
      #expect(desk.pages[2].turn.count == 1 && desk.pages[1].turn.count == 0)
      model.undo()
      hand.press(.delete)
      hand.press(.delete, isHeld: true)
      #expect(desk.pages.map(\.id) == pages.filter { $0 != pages[2] } && model.gridHand.page == pages[3])
      hand.press(.enter, flags: .command)
      #expect(model.gridIsOpen)
      // A sheet over them gives the keyboard back to them.
      hand.command("g", .option)
      hand.settle(0.4)
      #expect(desk.isInField)
      hand.press(.escape)
      hand.settle(0.3)
      #expect(stage.isInGrid && model.gridIsOpen)
      hand.press(.escape)
      hand.settle(0.3)
      #expect(!model.gridIsOpen && desk.isInStrip, "where it was before")
    }
  }

  @Test("The key for the small pages leads to them, and the arrows work there at once")
  func arrowsAfterChoosePages() async throws {
    try await Desk.report(4) { desk in
      desk.hand.command("p", .option)
      desk.hand.settle(0.1)
      desk.hand.press(.down)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.isInStrip && desk.model.currentPage == desk.pages[1].id)
    }
  }

  @Test("All pages are found by name, with what can be done to each, and nothing that lies under them is")
  func allPagesByName() async throws {
    try await Desk.report(5) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let pages = desk.pages.map(\.id)
      #expect(hand.frame(of: "Draw") != nil)
      model.gridIsOpen = true
      hand.settle(0.4)
      #expect(hand.frame(of: "Draw") == nil && hand.frame(of: "Yours") == nil && hand.frame(of: "Find") != nil)
      #expect(hand.perform("Choose", on: "Page 3") && model.selectedPages == [pages[2]])
      #expect(hand.perform("Move down", on: "Page 1"))
      #expect(desk.pages.map(\.id) == [pages[1], pages[0]] + pages[2...])
      #expect(hand.perform("Move up", on: "Page 2") && desk.pages.map(\.id) == pages)
      // With the pointer a press goes there, and beside the pages it lets go of the chosen ones.
      let page = try #require(hand.frame(of: "Page 2"))
      hand.click(CGPoint(x: page.minX - 14, y: page.midY))
      #expect(model.selectedPages.isEmpty && model.gridIsOpen)
      #expect(hand.press("Page 4"))
      hand.settle(0.5)
      #expect(!model.gridIsOpen && model.currentPage == pages[3] && hand.frame(of: "Draw") != nil && desk.isOnPaper)
    }
  }
}
