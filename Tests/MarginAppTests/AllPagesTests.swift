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
      desk.hand.command("p", .control)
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
      #expect(hand.frame(of: "More") == nil, "only what lies over them")
      #expect(hand.frame(of: "Draw") != nil && hand.frame(of: "Find") != nil)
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

  @Test("Under all pages stands how many are chosen, and what is done with those")
  func footOfAllPages() async throws {
    try await Desk.report(6, size: CGSize(width: 900, height: 600)) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let words = Words.current.pages
      let ids = desk.pages.map(\.id)
      hand.command("3", .option)
      hand.settle(0.4)
      #expect(hand.press(words.leaveOutThese(1)) && model.heldPages.isEmpty, "none is chosen yet")
      model.select(pages: [ids[1], ids[2]])
      #expect(hand.press(words.leaveOutThese(1)) && model.heldPages.map(\.id) == Array(ids[1...2]))
      #expect(words.allCount(6, 2) == "6 pages, 2 left out" && words.chosenPages(1) == "1 page chosen")
      #expect(model.gridIsOpen && hand.press("Done") && !model.gridIsOpen)
    }
  }

  /// The ways out of all pages.
  @MainActor private func waysOut(_ desk: Desk) -> [(name: String, go: () throws -> Void)] {
    let (hand, model) = (desk.hand, desk.model)
    return [
      ("Done", { #expect(hand.press("Done")) }),
      ("the key", { hand.command("3", .option) }),
      ("the menu", { #expect(hand.choose("All Pages")) }),
      ("a click on a page", { #expect(hand.press("Page 1")) }),
      (
        "a double click on a page",
        {
          let page = try #require(hand.frame(of: "Page 1"))
          hand.click(CGPoint(x: page.midX, y: page.midY), clicks: 2)
        }
      ),
      ("Return", { hand.press(.enter) }),
      (
        "a tool",
        {
          #expect(hand.press("Draw"))
          model.choose(nil)
        }
      ),
      (
        "the number of a page",
        {
          hand.command("g", .option)
          hand.settle(0.4)
          hand.type("1")
          hand.press(.enter)
        }
      ),
    ]
  }

  @Test(
    "Whichever way all pages are left, those that were chosen there are let go of, and commands are about the one in view"
  )
  func leavingLetsGoOfTheChosen() async throws {
    try await Desk.report(8) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let ids = desk.pages.map(\.id)
      @MainActor func turns() -> [Int] { desk.pages.map(\.turn.count) }
      for (name, go) in self.waysOut(desk) {
        desk.scroll(0, 700, to: 300)
        hand.command("3", .option)
        hand.settle(0.5)
        hand.press(.home)
        hand.press(.right)
        hand.key(" ", code: 49)
        hand.press(.right)
        hand.key(" ", code: 49)
        #expect(model.gridIsOpen && model.selectedPages == [ids[1], ids[2]], "\(name)")
        try go()
        hand.settle(NSEvent.doubleClickInterval)
        #expect(!model.gridIsOpen && model.selectedPages.isEmpty, "\(name)")
        desk.scroll(5, 200, to: 300)
        hand.settle(0.3)
        #expect(model.currentPage == ids[5], "\(name)")
        hand.command("r")
        #expect(turns() == [0, 0, 0, 0, 0, 1, 0, 0], "\(name)")
        hand.command("z")
        hand.settle(0.2)
      }
    }
  }

  @Test("A last look lies over all pages and leaves them open, so those that are chosen stay chosen")
  func lookingAtTheChosen() async throws {
    try await Desk.report(8) { desk in
      let (hand, model) = (desk.hand, desk.model)
      hand.command("3", .option)
      hand.settle(0.5)
      hand.press(.right)
      hand.key(" ", code: 49)
      #expect(hand.press("Save as PDF…"))
      #expect(hand.wait(20) { model.copyToSend != nil })
      hand.press(.escape)
      hand.settle(0.5)
      #expect(model.gridIsOpen && model.selectedPages == [desk.pages[1].id])
      #expect(hand.press("Turn") && desk.pages.map(\.turn.count) == [0, 1, 0, 0, 0, 0, 0, 0])
    }
  }

  /// Every line that only says something, as VoiceOver finds it, and where it is from the top left of the window.
  @MainActor private func lines(_ hand: Hand) -> [String: CGRect] {
    // Being asked for a button is what makes SwiftUI tell of anything.
    _ = hand.frame(of: "Done")
    var found: [String: CGRect] = [:]
    func ask(_ object: NSObject, _ name: String) -> Any? {
      object.responds(to: NSSelectorFromString(name))
        ? object.perform(NSSelectorFromString(name))?.takeUnretainedValue() : nil
    }
    func look(in object: NSObject) {
      if ask(object, "accessibilityRole") as? String == NSAccessibility.Role.staticText.rawValue,
        let frame = (object.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue
      {
        let words = [ask(object, "accessibilityLabel"), ask(object, "accessibilityValue")].compactMap { $0 as? String }
        let place = hand.window.convertFromScreen(frame)
        for text in words {
          found[text] = CGRect(
            x: place.minX, y: hand.window.frame.height - place.maxY, width: place.width, height: place.height)
        }
      }
      for child in ask(object, "accessibilityChildren") as? [NSObject] ?? [] { look(in: child) }
    }
    if let content = hand.window.contentView { look(in: content) }
    return found
  }

  @Test(
    "The window says what a click does among all pages, and how pages are chosen",
    arguments: [Measure.smallestWindow, Measure.openingWindow])
  func sayingHowPagesAreChosen(_ size: CGSize) async throws {
    try await Desk.report(9, size: size) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let (goes, chooses) = ("Click a page to go to it.", "Hold ⌘ and click to choose pages.")
      let before = try #require(ToolbarPart.hint(for: model))
      hand.command("3", .option)
      hand.settle(0.5)
      #expect(ToolbarPart.hint(for: model) == goes)
      // VoiceOver finds both, and the one at the foot has room beside the buttons.
      let turn = try #require(hand.frame(of: "Turn"))
      let foot = try #require(self.lines(hand)[chooses])
      #expect(self.lines(hand)[goes] != nil && foot.minX >= 40 && foot.maxX < turn.minX)
      hand.key(" ", code: 49)
      hand.settle(0.3)
      #expect(ToolbarPart.hint(for: model) == "Hold ⌘ and click to choose more.", "a click alone would let go of it")
      #expect(self.lines(hand)["1 page chosen"] != nil && self.lines(hand)[chooses] == nil)
      hand.press(.escape)
      #expect(ToolbarPart.hint(for: model) == goes)
      hand.press(.escape)
      #expect(!model.gridIsOpen && ToolbarPart.hint(for: model) == before)
    }
  }

  /// Holds the button on a page and goes over the others.
  @MainActor private func carry(_ hand: Hand, _ way: [CGPoint]) {
    guard let first = way.first else { return }
    hand.mouse(.leftMouseDown, first)
    for (from, to) in zip(way, way.dropFirst()) {
      for step in 1...10 {
        let part = CGFloat(step) / 10
        hand.mouse(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part))
        hand.settle(0.01)
      }
    }
    hand.settle(0.1)
  }

  @Test("Among all pages one is carried to any place, also after the last one, and a line shows where it goes")
  func carryingAmongAllPages() async throws {
    try await Desk.report(9, size: CGSize(width: 900, height: 600)) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let pages = desk.pages.map(\.id)
      hand.command("3", .option)
      hand.settle(0.5)
      @MainActor func place(_ number: Int, _ side: CGFloat = 0.5) throws -> CGPoint {
        let frame = try #require(hand.frame(of: "Page \(number)"))
        return CGPoint(x: frame.minX + frame.width * side, y: frame.midY)
      }
      // The right half of a page is after it, and the left half before it.
      self.carry(hand, [try place(1), try place(3, 0.8)])
      hand.mouse(.leftMouseUp, try place(3, 0.8))
      hand.settle(0.5)
      #expect(desk.pages.map(\.id) == [pages[1], pages[2], pages[0]] + pages[3...])
      #expect(model.gridIsOpen && model.gridHand.page == pages[0])
      self.carry(hand, [try place(3), try place(1, 0.2)])
      hand.mouse(.leftMouseUp, try place(1, 0.2))
      hand.settle(0.5)
      #expect(desk.pages.map(\.id) == pages)

      // Escape puts it back and the pages stay open. So does letting go of it over the bar, or beside itself.
      self.carry(hand, [try place(1), try place(4)])
      hand.press(.escape)
      hand.mouse(.leftMouseUp, try place(4))
      hand.settle(0.3)
      #expect(model.gridIsOpen && desk.pages.map(\.id) == pages)
      self.carry(hand, [try place(2), CGPoint(x: 400, y: 20)])
      hand.mouse(.leftMouseUp, CGPoint(x: 400, y: 20))
      hand.settle(0.3)
      #expect(model.gridIsOpen && desk.pages.map(\.id) == pages)
      self.carry(hand, [try place(2), try place(2, 0.95)])
      hand.mouse(.leftMouseUp, try place(2, 0.95))
      hand.settle(0.3)
      #expect(model.gridIsOpen && desk.pages.map(\.id) == pages)

      // Those that were chosen go together, at the edge the pages go on by themselves, and there is a place at the end.
      model.select(pages: [pages[0], pages[2]])
      self.carry(hand, [try place(1), CGPoint(x: 450, y: 596)])
      hand.settle(1.5)
      let last = try #require(hand.frame(of: "Page 9"))
      #expect(last.maxY < 600)
      let end = CGPoint(x: last.maxX + 60, y: last.midY)
      hand.mouse(.leftMouseDragged, end)
      hand.settle(0.1)
      hand.mouse(.leftMouseUp, end)
      hand.settle(0.5)
      #expect(desk.pages.map(\.id) == [pages[1]] + pages[3...] + [pages[0], pages[2]])
      hand.command("z")
      #expect(desk.pages.map(\.id) == pages)

      // A hand that shakes a little still clicks.
      hand.press(.home)
      hand.settle(0.4)
      let shaken = try place(1)
      self.carry(hand, [shaken, CGPoint(x: shaken.x + 6, y: shaken.y)])
      hand.mouse(.leftMouseUp, CGPoint(x: shaken.x + 6, y: shaken.y))
      hand.settle(0.5)
      #expect(!model.gridIsOpen && model.currentPage == pages[0])
    }
  }
}
