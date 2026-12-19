import AppKit
import DeskKit
import MarginCore

import Testing

@testable import MarginApp
@testable import MarginUI

// Where the keyboard is, and where it goes back to.

extension Desk {
  /// Where a small page is in the window. They are counted from 0, and the list isn't scrolled.
  static func small(_ page: Int) -> CGPoint { CGPoint(x: 66, y: 114 + 141 * Double(page)) }

  /// Opens a report of so many full pages.
  static func report(
    _ count: Int, size: CGSize? = nil, _ work: @escaping @MainActor (Desk) throws -> Void
  ) async throws {
    try await self.work(.nothing, size: size) { desk in
      let file = try desk.files.add(Papers.report(count), named: "Report.pdf")
      try #require(desk.hand.open(file))
      try work(desk)
    }
  }

  var keyboard: NSResponder? { hand.window.firstResponder }
  var isOnPaper: Bool { keyboard === desk.view }
  var isInStrip: Bool { hand.controller.stage?.isInStrip == true }
  var isInField: Bool { (keyboard as? NSTextView)?.isFieldEditor == true }
}

extension WindowTests {
  // MARK: After a button

  @Test("After a button beside the paper, the keys go on working on what is selected")
  func keysAfterButtons() async throws {
    try await Desk.work(.agreement) { desk in
      let box = Mark.box(CGRect(x: 200, y: 300, width: 90, height: 60))
      desk.model.add(box, to: desk.pages[0].id)
      desk.hand.click(desk.hand.onPage(0, 200, 460))
      #expect(desk.model.selectedMark == box.id)
      #expect(desk.hand.press("Blue"))
      #expect(desk.marks()[0].ink == .blue && desk.isOnPaper)
      desk.hand.press(.right)
      #expect(desk.marks()[0].frame.minX == 201)
      desk.hand.press(.delete)
      #expect(desk.marks().isEmpty)

      #expect(desk.hand.press("Draw"))
      #expect(desk.model.tool == .draw && desk.isOnPaper)
      let before = desk.desk.scrolledTo.y
      desk.hand.key(" ", code: 49)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.desk.scrolledTo.y == before + desk.desk.viewport.height - 80)
    }
  }

  @Test("Typing goes on after a button beside it, and the caret stays where it was")
  func typingAfterButtons() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 442, 411))
      desk.hand.type("Keys")
      desk.hand.press(.left)
      let field = desk.keyboard
      #expect(desk.hand.press("Blue"))
      #expect(desk.keyboard === field)
      desk.hand.type("y")
      #expect(desk.model.typedText == "Keyys")
      // Also after something in the bar that has nothing to do with it.
      let place = try #require(desk.hand.frame(of: "Zoom"))
      desk.hand.mouse(.leftMouseDown, CGPoint(x: place.midX, y: place.midY))
      desk.hand.mouse(.leftMouseDragged, CGPoint(x: place.midX + 30, y: place.midY))
      desk.hand.mouse(.leftMouseUp, CGPoint(x: place.midX + 30, y: place.midY))
      desk.hand.settle(0.2)
      desk.hand.type("z")
      #expect(desk.model.typedText == "Keyyzs")
      // And a press on the paper ends it as ever.
      desk.hand.press(.escape)
      #expect(desk.model.typing == nil && desk.isOnPaper)
    }
  }

  @Test("Keys that the small pages have no use for are for the paper")
  func keysInTheStrip() async throws {
    try await Desk.report(8) { desk in
      desk.hand.click(Desk.small(1))
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.isInStrip && desk.model.currentPage == desk.pages[1].id)
      let before = desk.desk.scrolledTo.y
      desk.hand.key(" ", code: 49)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.desk.scrolledTo.y == before + desk.desk.viewport.height - 80)
      // The ones it knows are its own.
      desk.hand.click(Desk.small(1))
      desk.hand.press(.down)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.model.currentPage == desk.pages[2].id && desk.isInStrip)
    }
  }

  @Test("A number typed for the size gives the keyboard back, to the paper or to the text")
  func keyboardAfterTheZoom() async throws {
    try await Desk.work(.agreement) { desk in
      @MainActor func type(_ number: String) throws {
        var items: [MenuAnchor.Item] = []
        MenuAnchor.onShow = { items = $0 }
        defer { MenuAnchor.onShow = nil }
        #expect(desk.hand.press("Zoom"))
        guard case .choice(let title, _, let action) = items.last else {
          Issue.record("there is no menu")
          return
        }
        #expect(title == "Type a number…")
        action()
        desk.hand.settle(0.2)
        #expect(desk.isInField)
        desk.hand.type(number)
        desk.hand.press(.enter)
        desk.hand.wait { !desk.desk.isMoving }
      }
      try type("150")
      #expect(desk.desk.place.zoom == 1.5 && desk.isOnPaper)
      let before = desk.desk.scrolledTo.y
      desk.hand.press(.down)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.desk.scrolledTo.y == before + 56)
      desk.hand.press(.up)

      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 250, 411))
      desk.hand.type("Keys")
      try type("100")
      #expect(desk.desk.place.zoom == 1 && desk.model.typing != nil)
      desk.hand.type("!")
      #expect(desk.model.typedText == "Keys!")
    }
  }

  // MARK: Find

  @Test("While find is open, the keyboard stays wherever the person has put it")
  func keyboardWhileFinding() async throws {
    try await Desk.work(.agreement) { desk in
      let box = Mark.box(CGRect(x: 60, y: 60, width: 90, height: 60))
      desk.model.add(box, to: desk.pages[0].id)
      desk.hand.command("f")
      desk.hand.settle(0.4)
      #expect(desk.isInField)
      desk.hand.type("whitlock")
      #expect(desk.hand.wait { desk.model.foundPlaces.count == 7 })
      desk.hand.settle(0.5)
      desk.model.select(box.id)
      desk.hand.click(CGPoint(x: 160, y: 400))
      #expect(desk.isOnPaper)
      desk.hand.command("g")
      desk.hand.settle(0.4)
      #expect(desk.model.find.result == .found(current: 2, total: 7) && desk.isOnPaper)
      desk.model.select(box.id)
      desk.hand.press(.delete)
      #expect(desk.model.find.text == "whitlock" && desk.marks().isEmpty)
      // Asking for it again goes there, and closing it comes back.
      desk.hand.command("f")
      #expect(desk.isInField)
      desk.hand.press(.escape)
      desk.hand.settle(0.3)
      #expect(!desk.model.find.isOpen && desk.isOnPaper)
    }
  }

  @Test("What is copied from a field stays on this Mac too, and a password can't be copied at all")
  func copyingFromFields() async throws {
    try await Desk.work(.agreement) { desk in
      let everyones = NSPasteboard.general.changeCount
      desk.hand.command("f")
      desk.hand.settle(0.2)
      #expect(desk.isInField)
      desk.hand.type("tenant")
      desk.hand.command("a")
      desk.hand.command("c")
      #expect(desk.hand.clipboard.string(forType: .string) == "tenant" && desk.model.find.text == "tenant")
      desk.hand.command("x")
      desk.hand.settle(0.1)
      #expect(desk.model.find.text.isEmpty)
      desk.hand.type("landlord")
      #expect(desk.model.find.text == "landlord")
      #expect(NSPasteboard.general.changeCount == everyones)
    }
    let (field, letters) = (NSSecureTextField(), NSTextView())
    // As macOS does when it lends them to each other.
    letters.setValue(field, forKey: "delegate")
    letters.string = "a password"
    letters.selectAll(nil)
    #expect(!Application.copies(#selector(NSText.copy(_:)), in: letters), "that is left to the Mac, which refuses")
    // And the real app sends everything through this.
    let send = #selector(NSApplication.sendAction(_:to:from:))
    #expect(
      class_getMethodImplementation(Application.self, send) != class_getMethodImplementation(NSApplication.self, send))
  }

  @Test("A double click on the magnifier opens find and leaves it open")
  func doubleClickOnFind() async throws {
    try await Desk.work(.agreement) { desk in
      let place = try #require(desk.hand.frame(of: "Find"))
      desk.doubleClick(CGPoint(x: place.midX, y: place.midY))
      desk.hand.settle(0.3)
      #expect(desk.model.find.isOpen && desk.isInField)
      // A click on the cross that is meant as one still closes it.
      desk.hand.settle(NSEvent.doubleClickInterval)
      #expect(desk.hand.press("Close find"))
      desk.hand.settle(0.2)
      #expect(!desk.model.find.isOpen && desk.isOnPaper)
      // And a double click on it doesn't open it again, because the magnifier is back in its place.
      for _ in 0..<2 {
        desk.hand.command("f")
        desk.hand.settle(NSEvent.doubleClickInterval)
        let cross = try #require(desk.hand.frame(of: "Close find"))
        desk.doubleClick(CGPoint(x: cross.midX, y: cross.midY))
        desk.hand.settle(0.3)
        #expect(!desk.model.find.isOpen && desk.isOnPaper)
      }
    }
  }

  // MARK: Keys of the menu while someone types

  @Test("In a text, Command with Delete and the arrows does what it does everywhere")
  func commandKeysInText() async throws {
    try await Desk.work(.agreement) { desk in
      let pages = desk.pages.map(\.id)
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 250, 411))
      desk.hand.type("wrong")
      desk.hand.press(.delete, flags: .command)
      #expect(desk.model.typedText.isEmpty && desk.model.typing != nil)
      desk.hand.type("right")
      desk.hand.press(.up, flags: .command)
      desk.hand.type("a")
      desk.hand.press(.down, flags: .command)
      desk.hand.type("z")
      #expect(desk.model.typedText == "arightz")
      #expect(desk.pages.map(\.id) == pages && desk.model.currentPage == pages[0])
      desk.hand.press(.escape)

      desk.hand.command("f")
      desk.hand.settle(0.4)
      desk.hand.type("abc")
      desk.hand.press(.delete, flags: .command)
      #expect(desk.model.find.text.isEmpty && desk.model.find.isOpen)
      #expect(desk.pages.map(\.id) == pages)
      // The menu still offers them to someone who opens it with the pointer.
      let item = try #require(desk.hand.menuItems.first { $0.title == "Hold Back Page" })
      #expect(desk.hand.isEnabled(item))
      desk.hand.press(.escape)
      desk.hand.settle(0.3)
      // On the paper they are about pages again.
      desk.hand.press(.down, flags: .command)
      #expect(desk.model.currentPage == pages[1])
      desk.hand.press(.delete, flags: .command)
      #expect(desk.pages.map(\.id) == [pages[0], pages[2]])
    }
  }

  // MARK: Tab

  @Test("Where nothing waits, Tab goes on to the next part of the window, and back")
  func tabWithoutBlanks() async throws {
    try await Desk.report(5) { desk in
      #expect(desk.isOnPaper)
      desk.hand.press(.tab)
      #expect(desk.isInStrip)
      desk.hand.press(.down)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.model.currentPage == desk.pages[1].id, "its keys work at once")
      desk.hand.press(.backTab)
      #expect(desk.isOnPaper)
      // Once round, however many stops there are.
      var stops = 0
      repeat {
        desk.hand.press(.tab)
        stops += 1
      } while !desk.isOnPaper && stops < 60
      #expect(desk.isOnPaper && stops > 1)
    }
  }

  @Test("In a form, Tab goes on once everything is filled in, and a key leads to the pages")
  func tabAfterTheLastBlank() async throws {
    try await Desk.work(.form) { desk in
      desk.hand.press(.tab)
      desk.hand.type("Nora")
      desk.hand.command("p", .option)
      #expect(desk.isInStrip && desk.model.typing == nil)
      desk.hand.press(.backTab)
      #expect(desk.isOnPaper)
      for (place, blank) in desk.model.allBlanks where desk.model.answer(in: place) == nil {
        if blank.kind == .tick, blank.choice != nil, blank.id != "cat" { continue }
        blank.kind == .tick
          ? desk.model.toggleTick(place) : desk.model.fill(place, with: "1", during: nil)
      }
      #expect(desk.model.waitingCount == 0)
      desk.hand.press(.tab)
      #expect(desk.model.activeBlank == nil && desk.isInStrip)
    }
  }

  @Test("After a sheet the keyboard is back in the small pages, if it was there")
  func keyboardAfterASheet() async throws {
    try await Desk.report(5) { desk in
      desk.hand.click(Desk.small(2))
      #expect(desk.isInStrip)
      desk.hand.command("g", .option)
      desk.hand.settle(0.4)
      #expect(desk.isInField)
      desk.hand.press(.escape)
      desk.hand.settle(0.3)
      #expect(desk.isInStrip)
      desk.hand.press(.down)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.model.currentPage == desk.pages[3].id)
      desk.hand.click(desk.hand.onPage(3, 10, 300))
      desk.hand.command("g", .option)
      desk.hand.settle(0.4)
      desk.hand.press(.escape)
      desk.hand.settle(0.3)
      #expect(desk.isOnPaper)
    }
  }
}
