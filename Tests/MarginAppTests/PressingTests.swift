import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// What a press on the paper does, whatever is in hand. The rules are in docs/BEHAVIOUR.md.
extension WindowTests {
  private static func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat = 80, _ height: CGFloat = 60)
    -> Mark
  {
    .box(CGRect(x: x, y: 792 - y - height, width: width, height: height))
  }

  // MARK: Letting go, and beginning anew

  @Test("Drawing or covering something new lets go of the old mark, so Delete can't take that")
  func newLetsGoOfOld() async throws {
    try await Desk.work(.agreement) { desk in
      let old = Self.box(400, 120)
      desk.model.add(old, to: desk.pages[0].id)
      desk.take("d")
      desk.set { $0.draw.shape = .circle }
      desk.hand.click(desk.hand.onPage(0, 400, 150))
      #expect(desk.model.selectedMark == old.id)
      desk.hand.drag(from: desk.hand.onPage(0, 200, 120), to: desk.hand.onPage(0, 260, 160))
      #expect(desk.marks().count == 2 && desk.model.selectedMarks.isEmpty)
      desk.hand.press(.delete)
      #expect(desk.marks().count == 2)

      desk.hand.press(.escape)
      desk.take("b")
      desk.hand.click(desk.hand.onPage(0, 190, 526))
      desk.hand.click(desk.hand.onPage(0, 190, 526))
      #expect(desk.model.selected?.mark.isBlackout == true)
      desk.hand.drag(from: desk.hand.onPage(0, 75, 675), to: desk.hand.onPage(0, 200, 675))
      desk.hand.press(.delete)
      #expect(desk.marks().count(where: \.isBlackout) == 2, "nothing is uncovered")
    }
  }

  @Test("Escape during a drag also gives back what was selected before")
  func escapeGivesBackSelection() async throws {
    try await Desk.work(.agreement) { desk in
      let (one, other) = (Self.box(400, 120), Self.box(200, 120))
      for mark in [one, other] { desk.model.add(mark, to: desk.pages[0].id) }
      desk.hand.click(desk.hand.onPage(0, 400, 150))
      for tool in ["", "d"] {
        if !tool.isEmpty { desk.model.choose(.draw) }
        desk.model.select(one.id)
        desk.hand.mouse(.leftMouseDown, desk.hand.onPage(0, 200, 150))
        for step in 1...8 {
          desk.hand.mouse(.leftMouseDragged, desk.hand.onPage(0, 200 + 5 * Double(step), 200))
        }
        #expect(desk.model.selectedMark != one.id)
        desk.hand.press(.escape)
        #expect(desk.model.selectedMark == one.id && desk.marks() == [one, other])
        desk.hand.mouse(.leftMouseUp, desk.hand.onPage(0, 240, 200))
        #expect(desk.marks() == [one, other])
      }
    }
  }

  @Test("With something selected a click on bare paper only lets go", arguments: ["t", "s", "f", ""])
  func clickLetsGo(letter: String) async throws {
    try await Desk.work(.statement, hasSignature: true) { desk in
      let mark = Self.box(300, 400)
      desk.model.add(mark, to: desk.pages[0].id)
      if !letter.isEmpty { desk.take(letter) }
      let tool = desk.model.tool
      desk.model.select(mark.id)
      desk.hand.click(desk.hand.onPage(0, 150, 560))
      desk.hand.settle(0.2)
      #expect(desk.model.selectedMarks.isEmpty && desk.model.typing == nil)
      #expect(desk.marks() == [mark] && desk.model.tool == tool)
    }
  }

  @Test("A drag that begins on a box or on a line to sign selects words, and doesn't count there")
  func slidingAway() async throws {
    try await Desk.work(.form) { desk in
      desk.readWords()
      for tool in [HandTool.fill, nil] {
        desk.model.choose(tool)
        desk.hand.drag(from: desk.hand.onPage(0, 468, 267), to: desk.hand.onPage(0, 100, 290))
        #expect(desk.marks().isEmpty && desk.model.hasSelectedWords)
        desk.hand.press(.escape)
        // A hand that shakes a little has still clicked.
        desk.hand.drag(from: desk.hand.onPage(0, 468, 267), to: desk.hand.onPage(0, 469, 268))
        #expect(desk.marks().count == 1)
        desk.hand.command("z")
      }
    }
    for hasSignature in [true, false] {
      try await Desk.work(.agreement, hasSignature: hasSignature) { desk in
        desk.desk.reveal(desk.pages[1].id, nil, isGentle: false)
        desk.hand.waitUntilSharp()
        desk.readWords()
        desk.hand.drag(from: desk.hand.onPage(1, 480, 620), to: desk.hand.onPage(1, 100, 560))
        #expect(desk.marks(1).isEmpty && desk.model.sheet == nil && desk.model.hasSelectedWords)
      }
    }
  }

  @Test("On a page without words a drag with Fill makes no blank, and a click does")
  func draggingOverAPicture() async throws {
    try await Desk.work(.nothing) { desk in
      let photo = try desk.files.add(try Scans.picture(of: []), named: "Photo.png")
      #expect(desk.hand.open(photo))
      desk.readWords()
      desk.take("f")
      desk.hand.drag(from: desk.hand.onPage(0, 100, 300), to: desk.hand.onPage(0, 260, 360))
      desk.hand.settle(0.3)
      #expect(desk.model.allBlanks.isEmpty && desk.model.typing == nil)
      desk.hand.click(desk.hand.onPage(0, 100, 300))
      #expect(desk.hand.wait { desk.model.typing != nil })
    }
  }

  @Test("A double click marks or covers the word, and selects nothing that is in the way then")
  func doubleClickMarks() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("d")
      desk.set { $0.draw.shape = .highlighter }
      desk.readWords()
      let place = desk.hand.onPage(0, 190, 526)
      desk.hand.click(place, clicks: 2)
      #expect(desk.marks().count == 1 && desk.model.selectedMarks.isEmpty)
      // So the next word can be taken where the dots of the first would be.
      desk.hand.drag(from: desk.hand.onPage(0, 204, 526), to: desk.hand.onPage(0, 212, 526))
      #expect(desk.marks().count == 2)
      desk.hand.press(.escape)
      desk.take("b")
      desk.hand.click(desk.hand.onPage(0, 110, 539), clicks: 2)
      #expect(desk.marks().count == 3 && desk.model.selectedMarks.isEmpty)
    }
  }

  // MARK: Taking hold

  @Test("A small mark that is selected is moved by its middle, and changed by its dots")
  func smallMarks() async throws {
    try await Desk.work(.agreement) { desk in
      let black = Mark.blackout(CGRect(x: 200, y: 560, width: 24, height: 12))
      desk.model.add(black, to: desk.pages[0].id)
      desk.model.select(black.id)
      for x in [202.0, 212, 222] {
        let from = desk.hand.onPage(0, x, 792 - 566)
        #expect(desk.pointer(at: from) == .openHand)
        desk.hand.drag(from: from, to: desk.hand.onPage(0, x + 20, 792 - 546))
        #expect(desk.mark(black.id)?.frame.isNear(black.frame.offsetBy(dx: 20, dy: -20)) == true)
        desk.hand.command("z")
      }
      let dot = try desk.dot(.right)
      #expect(desk.pointer(at: dot) == .resizeLeftRight)
      #expect(desk.pointer(at: try desk.dot(.top)) == .resizeUpDown)
      desk.hand.drag(from: dot, to: dot + desk.hand.onPage(0, 30, 0) - desk.hand.onPage(0, 0, 0))
      let wide = CGRect(x: 200, y: 560, width: 54, height: 12)
      #expect(desk.mark(black.id)?.frame.isNear(wide) == true)

      // The middle of a short arrow moves it too.
      let arrow = Mark.arrow(from: CGPoint(x: 300, y: 500), to: CGPoint(x: 314, y: 500))
      desk.model.add(arrow, to: desk.pages[0].id)
      desk.model.select(arrow.id)
      desk.hand.drag(from: desk.hand.onPage(0, 307, 292), to: desk.hand.onPage(0, 327, 312))
      #expect(desk.mark(arrow.id)?.frame.isNear(arrow.frame.offsetBy(dx: 20, dy: -20)) == true)
    }
  }

  @Test("A mark that is selected is moved from inside, with every tool", arguments: HandTool.allCases)
  func movingWithTools(tool: HandTool) async throws {
    try await Desk.work(.agreement, hasSignature: true) { desk in
      let mark = Self.box(200, 120, 100, 80)
      desk.model.add(mark, to: desk.pages[0].id)
      desk.model.choose(tool)
      desk.readWords()
      desk.model.select(mark.id)
      let middle = desk.hand.onPage(0, 250, 160)
      #expect(desk.pointer(at: middle) == .openHand)
      desk.hand.drag(from: middle, to: desk.hand.onPage(0, 290, 190))
      #expect(desk.marks().map(\.frame).count == 1)
      #expect(desk.marks()[0].frame.isNear(mark.frame.offsetBy(dx: 40, dy: -30)))
      #expect(desk.model.tool == tool && desk.model.selectedMark == mark.id)
    }
  }

  @Test("Text is moved with Text in hand, and on bare paper a drag begins to type where it began")
  func draggingWithText() async throws {
    try await Desk.work(.agreement) { desk in
      let note = Mark.text("Ask first", at: CGPoint(x: 300, y: 600), on: desk.pages[0])
      desk.model.add(note, to: desk.pages[0].id)
      desk.take("t")
      let place = desk.hand.onPage(0, 320, 200)
      desk.hand.drag(from: place, to: desk.hand.onPage(0, 350, 180))
      #expect(desk.mark(note.id)?.frame.isNear(note.frame.offsetBy(dx: 30, dy: 20)) == true)
      #expect(desk.model.selectedMark == note.id && desk.model.typing == nil)
      desk.hand.press(.escape)
      desk.hand.drag(from: desk.hand.onPage(0, 320, 120), to: desk.hand.onPage(0, 380, 150))
      desk.hand.type("Here")
      let typed = try #require(desk.marks().last)
      #expect(desk.model.typing?.mark == typed.id && abs(typed.frame.minX - 320) < 1)
    }
  }

  @Test("Inside a large box everything can still be used")
  func insideABox() async throws {
    try await Desk.work(.agreement) { desk in
      let (large, small) = (Self.box(40, 500, 270, 110), Self.box(200, 590, 12, 12))
      for mark in [large, small] { desk.model.add(mark, to: desk.pages[0].id) }
      desk.hand.scroll(300)
      desk.hand.waitUntilSharp()
      desk.readWords()
      desk.hand.click(desk.hand.onPage(0, 40, 560))
      #expect(desk.model.selectedMark == large.id)
      desk.hand.click(desk.hand.onPage(0, 200, 596))
      #expect(desk.model.selectedMark == small.id, "the small one lies on top")
      desk.hand.click(desk.hand.onPage(0, 40, 560))
      desk.hand.click(desk.hand.onPage(0, 100, 526))
      #expect(desk.model.selectedMark == nil, "its middle is empty")
      desk.hand.click(desk.hand.onPage(0, 205, 526), clicks: 2)
      #expect(desk.model.selectedText == "Ellis")
      #expect(desk.marks() == [large, small])
    }
  }

  @Test("Text that lies on a blank is taken before the blank, and a highlight isn't")
  func onABlank() async throws {
    try await Desk.work(.form) { desk in
      let note = Mark.text("Nora", at: CGPoint(x: 60, y: 792 - 104), on: desk.pages[0])
      desk.model.add(note, to: desk.pages[0].id)
      desk.model.choose(nil)
      desk.hand.drag(from: desk.hand.onPage(0, 70, 112), to: desk.hand.onPage(0, 80, 117))
      #expect(desk.mark(note.id)?.frame.isNear(note.frame.offsetBy(dx: 10, dy: -5)) == true)
      desk.hand.click(desk.hand.onPage(0, 80, 117))
      #expect(desk.model.selectedMark == note.id && desk.model.typing == nil)
      desk.hand.press(.delete)
      desk.model.add(
        Mark(.highlight(Highlight([CGRect(x: 40, y: 792 - 126, width: 322, height: 22)]))),
        to: desk.pages[0].id)
      desk.hand.click(desk.hand.onPage(0, 80, 117))
      #expect(desk.model.activeBlank?.blank == "name")
    }
  }

  // MARK: From page to page

  @Test("A mark is carried to the next page whole, and Undo takes it back")
  func toAnotherPage() async throws {
    try await Desk.work(.agreement) { desk in
      let (under, mark, over) = (Self.box(90, 690), Self.box(100, 700, 80, 40), Self.box(110, 710))
      for mark in [under, mark, over] { desk.model.add(mark, to: desk.pages[0].id) }
      desk.hand.scroll(500)
      desk.hand.waitUntilSharp()
      desk.hand.mouse(.leftMouseDown, desk.hand.onPage(0, 100, 735))
      // It stays whole on the first page for as long as the pointer is there.
      desk.hand.mouse(.leftMouseDragged, desk.hand.onPage(0, 130, 790))
      #expect(desk.mark(mark.id)?.frame.isNear(CGRect(x: 130, y: 0, width: 80, height: 40)) == true)
      for y in stride(from: 20.0, through: 135, by: 15) {
        desk.hand.mouse(.leftMouseDragged, desk.hand.onPage(1, 150, y))
      }
      desk.hand.mouse(.leftMouseUp, desk.hand.onPage(1, 150, 135))
      desk.hand.settle()
      #expect(desk.marks() == [under, over] && desk.marks(1).map(\.id) == [mark.id])
      #expect(desk.marks(1)[0].frame.isNear(CGRect(x: 150, y: 652, width: 80, height: 40)))
      #expect(desk.model.selectedMark == mark.id && desk.model.packet.undoName == "Move Box")
      desk.hand.command("z")
      #expect(desk.marks() == [under, mark, over] && desk.marks(1).isEmpty)
      desk.hand.command("z", .shift)
      #expect(desk.marks(1).map(\.id) == [mark.id])
      desk.hand.command("z")
      // There and back again changes nothing, not even what lies on what.
      desk.hand.drag(
        [(0, 100.0, 735.0), (1, 150, 100), (1, 150, 200), (0, 130, 735), (0, 100, 735)]
          .map { desk.hand.onPage($0.0, $0.1, $0.2) })
      #expect(desk.marks() == [under, mark, over] && desk.model.packet.undoName == "Draw Box")
    }
  }

  @Test("A black area can't be pushed off its page, and nothing is said about it")
  func blackAtTheEdge() async throws {
    try await Desk.work(.agreement) { desk in
      let black = Mark.blackout(CGRect(x: 20, y: 560, width: 60, height: 14))
      desk.model.add(black, to: desk.pages[0].id)
      desk.hand.drag(from: desk.hand.onPage(0, 50, 225), to: desk.hand.onPage(0, -180, 225))
      #expect(desk.mark(black.id)?.frame.isNear(CGRect(x: 0, y: 560, width: 60, height: 14)) == true)
      // Against the edge nothing adds up that would have to be taken back.
      for _ in 0..<6 { desk.hand.press(.left) }
      desk.hand.press(.right)
      #expect(abs((desk.mark(black.id)?.frame.minX ?? 0) - 1) < 0.01)
      #expect(desk.model.message == nil)
      let dot = try desk.dot(.right)
      desk.hand.drag(from: dot, to: dot + CGPoint(x: 900, y: 0))
      #expect(desk.mark(black.id)?.frame.maxX == 612, "it ends with the paper")
    }
  }

  // MARK: While something is held

  @Test("What is held stays under the pointer while the wheel is turned or the page gets larger")
  func wheelWhileHolding() async throws {
    try await Desk.work(.agreement) { desk in
      let mark = Self.box(200, 300)
      desk.model.add(mark, to: desk.pages[0].id)
      let place = desk.hand.onPage(0, 200, 330)
      desk.hand.mouse(.leftMouseDown, place)
      let held = place + CGPoint(x: 20, y: 10)
      desk.hand.mouse(.leftMouseDragged, held)
      @MainActor func isHeld() -> Bool {
        guard let page = desk.model.packet.page(with: mark.id), let now = page[mark.id],
          let index = desk.model.packet.index(of: page.id)
        else { return false }
        return desk.hand.onPage(index, now.frame.minX, page.size.height - now.frame.minY - 30)
          .isNear(held, within: 1)
      }
      #expect(isHeld())
      desk.hand.wheel(2)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.desk.scrolledTo.y > 60 && isHeld())
      // The desk is laid out for that with each picture of the screen, and not with each report.
      let laidOut = desk.desk.layoutChange
      for _ in 0..<4 { desk.hand.scroll(-10, flags: .command, at: held) }
      #expect(desk.desk.layoutChange == laidOut)
      desk.hand.settle(0.1)
      #expect(desk.desk.place.zoom > 1.5 && isHeld() && desk.desk.lead == nil)
      desk.hand.mouse(.leftMouseUp, held)
      #expect(isHeld())
      desk.hand.command("z")
      #expect(desk.marks() == [mark])
    }
  }

  @Test("The page goes on scrolling while something is held at the foot of the window")
  func holdingAtTheEdge() async throws {
    try await Desk.work(.agreement) { desk in
      let mark = Self.box(200, 300)
      desk.model.add(mark, to: desk.pages[0].id)
      desk.hand.mouse(.leftMouseDown, desk.hand.onPage(0, 200, 330))
      let edge = CGPoint(x: desk.hand.onPage(0, 200, 0).x, y: desk.hand.window.frame.height - 6)
      desk.hand.mouse(.leftMouseDragged, edge + CGPoint(x: 0, y: -200))
      desk.hand.settle(0.1)
      #expect(desk.desk.scrolledTo.y == 0)
      desk.hand.mouse(.leftMouseDragged, edge)
      desk.hand.settle(0.3)
      let first = desk.desk.scrolledTo.y
      desk.hand.settle(0.3)
      #expect(first > 40 && desk.desk.scrolledTo.y > first + 40)
      desk.hand.mouse(.leftMouseUp, edge)
      let rest = desk.desk.scrolledTo.y
      desk.hand.settle(0.2)
      #expect(desk.desk.scrolledTo.y == rest)
    }
  }

  @Test("What is picked up near the edge doesn't scroll before it was carried away from there")
  func pickingUpAtTheEdge() async throws {
    try await Desk.work(.agreement) { desk in
      let place = CGPoint(x: desk.hand.onPage(0, 100, 0).x, y: desk.hand.window.frame.height - 30)
      desk.readWords()
      desk.hand.mouse(.leftMouseDown, place)
      desk.hand.mouse(.leftMouseDragged, place + CGPoint(x: 20, y: 0))
      desk.hand.settle(0.3)
      #expect(desk.desk.scrolledTo.y == 0)
      desk.hand.mouse(.leftMouseDragged, place + CGPoint(x: 20, y: -100))
      desk.hand.settle(0.05)
      desk.hand.mouse(.leftMouseDragged, place + CGPoint(x: 20, y: 10))
      desk.hand.settle(0.3)
      #expect(desk.desk.scrolledTo.y > 20)
      desk.hand.mouse(.leftMouseUp, place)
    }
  }

  @Test("The other button does nothing during a drag, and a drag without an end is taken back")
  func brokenOff() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      desk.hand.mouse(.leftMouseDown, desk.hand.onPage(0, 75, 675))
      desk.hand.mouse(.leftMouseDragged, desk.hand.onPage(0, 190, 675))
      #expect(desk.hand.menu(at: desk.hand.onPage(0, 190, 675)) == nil)
      let live = try #require(desk.desk.pageLayers[desk.pages[0].id]?.live)
      #expect(live.sublayers?.count == 1)
      // The button was let go where nobody said so.
      desk.hand.mouse(.leftMouseDown, desk.hand.onPage(0, 300, 250))
      desk.hand.mouse(.leftMouseUp, desk.hand.onPage(0, 300, 250))
      #expect(live.sublayers?.isEmpty != false && desk.marks().isEmpty)
      desk.hand.press(.escape)
      desk.take("d")
      desk.hand.mouse(.leftMouseDown, desk.hand.onPage(0, 75, 275))
      desk.hand.mouse(.leftMouseDragged, desk.hand.onPage(0, 190, 275))
      desk.hand.mouse(.leftMouseDown, desk.hand.onPage(0, 300, 250))
      desk.hand.press(.escape)
      desk.hand.mouse(.leftMouseUp, desk.hand.onPage(0, 300, 250))
      #expect(desk.marks().isEmpty && NSEvent.isMouseCoalescingEnabled)
    }
  }

  @Test("A mark that is deleted while it is held is gone, and that is all")
  func deletedWhileHeld() async throws {
    try await Desk.work(.agreement) { desk in
      for _ in 0..<2 { desk.model.add(Self.box(200, 300), to: desk.pages[0].id) }
      desk.model.select(desk.marks()[1].id)
      for handle in [nil, Mark.Handle.right] {
        let place = try handle.map(desk.dot) ?? desk.hand.onPage(0, 240, 330)
        desk.hand.mouse(.leftMouseDown, place)
        desk.hand.mouse(.leftMouseDragged, place + CGPoint(x: 20, y: 20))
        let left = desk.marks().count - 1
        desk.hand.press(.delete)
        desk.hand.mouse(.leftMouseDragged, place + CGPoint(x: 40, y: 20))
        desk.hand.mouse(.leftMouseUp, place + CGPoint(x: 40, y: 20))
        #expect(desk.marks().count == left && desk.model.message == nil)
        if let last = desk.marks().last { desk.model.select(last.id) }
      }
    }
  }

  @Test("The other button does nothing while typed letters are being selected")
  func brokenOffInAText() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      desk.hand.type("Who keeps the keys?")
      let places = try #require(desk.marks().first?.note).letterPlaces
      @MainActor func at(_ index: Int) -> CGPoint {
        let caret = places.caret(before: index)
        return desk.hand.onPage(0, caret.midX, 792 - caret.midY)
      }
      let view = try #require(desk.hand.window.firstResponder as? TypingView)
      desk.hand.mouse(.leftMouseDown, at(4))
      desk.hand.mouse(.leftMouseDragged, at(9))
      #expect(desk.hand.menu(at: at(7)) == nil)
      #expect(view.selectedRange() == NSRange(location: 4, length: 5))
      desk.hand.mouse(.leftMouseDragged, at(13))
      desk.hand.mouse(.leftMouseUp, at(13))
      #expect(view.selectedRange() == NSRange(location: 4, length: 9))
      #expect(desk.hand.menu(at: at(7))?.item(withTitle: "Copy") != nil, "afterwards it opens")
    }
  }

  @Test("Escape during a drag, and a drag back to its beginning, leave Redo as it was")
  func redoAfterEscape() async throws {
    try await Desk.work(.agreement) { desk in
      let mark = Self.box(200, 300)
      desk.model.add(mark, to: desk.pages[0].id)
      desk.take("d")
      desk.hand.drag(from: desk.hand.onPage(0, 300, 200), to: desk.hand.onPage(0, 360, 230))
      let drawn = desk.marks()
      desk.hand.press(.escape)
      desk.hand.command("z")
      let edge = desk.hand.onPage(0, 200, 330)
      desk.hand.mouse(.leftMouseDown, edge)
      desk.hand.mouse(.leftMouseDragged, edge + CGPoint(x: 30, y: 30))
      #expect(desk.marks() != [mark])
      desk.hand.press(.escape)
      desk.hand.mouse(.leftMouseUp, edge + CGPoint(x: 30, y: 30))
      #expect(desk.marks() == [mark])
      desk.hand.drag([edge, edge + CGPoint(x: 30, y: 30), edge])
      #expect(desk.marks() == [mark])
      desk.hand.command("z", .shift)
      #expect(desk.marks() == drawn)
    }
  }

  // MARK: The keys

  @Test("After Undo the arrow keys count anew")
  func nudgingAfterUndo() async throws {
    try await Desk.work(.agreement) { desk in
      let mark = Self.box(200, 300)
      desk.model.add(mark, to: desk.pages[0].id)
      desk.model.select(mark.id)
      for _ in 0..<12 { desk.hand.press(.right) }
      #expect(desk.marks()[0].frame.minX == 212)
      desk.hand.command("z")
      desk.hand.press(.right)
      #expect(desk.marks()[0].frame.minX == 201)
    }
  }

  @Test("Letters pick up nothing while a blank is lit, or while something is selected")
  func lettersElsewhere() async throws {
    try await Desk.work(.form) { desk in
      let tick = BlankPlace(page: desk.pages[0].id, blank: "cat")
      desk.model.goToBlank(tick)
      desk.hand.type("Dog")
      #expect(desk.model.tool == .fill && desk.model.activeBlank == tick)
      desk.hand.press(.escape)
      let note = Mark.text("Old", at: CGPoint(x: 300, y: 300), on: desk.pages[0])
      desk.model.add(note, to: desk.pages[0].id)
      desk.model.choose(nil)
      desk.hand.click(desk.hand.onPage(0, 310, 500))
      #expect(desk.model.selectedMark == note.id)
      desk.hand.type("Best")
      #expect(desk.model.tool == nil && desk.model.sheet == nil)
      #expect(desk.model.selectedMark == note.id && desk.marks() == [note])
      desk.hand.press(.escape)
      desk.hand.type("s")
      #expect(desk.model.tool == .sign && desk.model.sheet == nil, "a letter opens no sheet")
    }
  }

  // MARK: Staying where one is

  @Test("Undo and the arrow keys leave the page alone while the mark can be seen")
  func pageStays() async throws {
    try await Desk.work(.agreement) { desk in
      // In the lowest part of the window.
      let height = desk.hand.window.frame.height
      let foot = (height - 70 - desk.hand.onPage(0, 0, 0).y) / CGFloat(desk.desk.place.zoom)
      desk.take("d")
      desk.hand.drag(from: desk.hand.onPage(0, 30, foot), to: desk.hand.onPage(0, 70, foot + 12))
      let mark = try #require(desk.marks().first)
      desk.hand.click(desk.hand.onPage(0, 30, foot))
      #expect(desk.model.selectedMark == mark.id)
      desk.hand.press(.up)
      desk.hand.press(.escape)
      for _ in 0..<2 { desk.hand.command("z") }
      desk.hand.settle(0.5)
      #expect(desk.marks().isEmpty && desk.desk.scrolledTo.y == 0)
      // Out of view it is gone to.
      desk.hand.scroll(1_200)
      desk.hand.settle(0.3)
      desk.hand.command("z", .shift)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.desk.scrolledTo.y < 600)
    }
  }

  @Test("Undo stays at what it changed, also while the caret is on another page")
  func undoBesideTheCaret() async throws {
    try await Desk.work(.agreement) { desk in
      let note = Mark.text("Ask first", at: CGPoint(x: 300, y: 600), on: desk.pages[0])
      desk.model.add(note, to: desk.pages[0].id)
      desk.desk.reveal(desk.pages[2].id, nil, isGentle: false)
      desk.hand.waitUntilSharp()
      desk.take("d")
      desk.hand.drag(from: desk.hand.onPage(2, 300, 300), to: desk.hand.onPage(2, 360, 330))
      let there = desk.desk.scrolledTo
      desk.desk.reveal(desk.pages[0].id, nil, isGentle: false)
      desk.hand.waitUntilSharp()
      desk.hand.click(desk.hand.onPage(0, 320, 200), clicks: 2)
      #expect(desk.model.typing?.mark == note.id)
      desk.hand.scroll(there.y - desk.desk.scrolledTo.y)
      desk.hand.settle(0.2)
      #expect(desk.desk.scrolledTo == there)
      desk.hand.command("z")
      #expect(desk.marks(2).isEmpty && desk.desk.scrolledTo == there, "it didn't jump away")
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.desk.scrolledTo == there && desk.model.typing != nil)
    }
  }

  // MARK: The menu under the pointer

  @Test("The menu is about what lies under the pointer")
  func menuIsAboutThePlace() async throws {
    try await Desk.work(.agreement) { desk in
      let mark = Self.box(200, 120)
      desk.model.add(mark, to: desk.pages[0].id)
      desk.readWords()
      desk.model.select(mark.id)
      var titles = desk.hand.menu(at: desk.hand.onPage(0, 240, 150))?.items.map(\.title) ?? []
      #expect(titles.contains("Delete"), "inside the mark that is selected")
      titles = desk.hand.menu(at: desk.hand.onPage(0, 400, 250))?.items.map(\.title) ?? []
      #expect(titles.first == "Turn Page Right" && desk.model.selectedMarks.isEmpty)
      // Words that are selected stay selected.
      desk.hand.click(desk.hand.onPage(0, 205, 526), clicks: 2)
      titles = desk.hand.menu(at: desk.hand.onPage(0, 205, 526))?.items.map(\.title) ?? []
      #expect(titles.contains("Copy") && desk.model.selectedText == "Ellis")
    }
  }

  // MARK: Double clicks

  @Test("The second press of a double click ticks, signs, writes and makes nothing")
  func secondPressOnPaper() async throws {
    try await Desk.work(.form) { desk in
      desk.doubleClick(desk.hand.onPage(0, 468, 267))
      #expect(desk.marks().count == 1, "the tick of the first one stays")
      desk.hand.settle(NSEvent.doubleClickInterval)
      desk.hand.click(desk.hand.onPage(0, 468, 267))
      #expect(desk.marks().isEmpty, "and a press that is meant takes it away")
    }
    try await Desk.work(.statement, hasSignature: true) { desk in
      let box = Mark.box(CGRect(x: 300, y: 620, width: 60, height: 40))
      desk.model.add(box, to: desk.pages[0].id)
      desk.hand.settle(0.3)
      for letter in ["s", "t", "f"] {
        desk.take(letter)
        desk.model.select(box.id)
        desk.doubleClick(desk.hand.onPage(0, 90, 560))
        desk.hand.settle(0.2)
        #expect(desk.model.selectedMarks.isEmpty && desk.marks().count == 1, "\(letter)")
        #expect(desk.model.typing == nil && desk.model.activeBlank == nil, "\(letter)")
        desk.hand.press(.escape)
      }
      // Where nothing was selected the first press has begun a text, and typing goes on.
      desk.hand.settle(NSEvent.doubleClickInterval)
      desk.take("t")
      desk.doubleClick(desk.hand.onPage(0, 90, 560))
      desk.hand.type("Hi")
      #expect(desk.model.typedText == "Hi" && desk.marks().count == 2)
    }
  }
}
