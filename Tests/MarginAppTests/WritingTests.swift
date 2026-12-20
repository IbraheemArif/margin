import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// The Text tool: where words begin, how far they go, and what the keys do in them.
extension WindowTests {
  private func textView(_ desk: Desk) throws -> TypingView {
    try #require(desk.hand.window.firstResponder as? TypingView)
  }

  private func note(_ index: Int, _ desk: Desk) throws -> TextNote {
    try #require(desk.marks().count > index)
    return try #require(desk.marks()[index].note)
  }

  // MARK: Where it begins

  @Test("A text that is cleared and written anew stays in its place, as large as it was")
  func writtenAnew() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      desk.hand.type("one")
      desk.set { $0.text.size = 20 }
      desk.hand.press(.escape)
      desk.set { $0.text.size = 12 }
      desk.hand.click(desk.hand.onPage(0, 320, 240))
      desk.hand.type("two")
      desk.hand.press(.escape)
      let before = try self.note(0, desk)
      desk.hand.click(desk.hand.onPage(0, 330, 180), clicks: 2)
      let caret = try #require(desk.desk.sheet(of: desk.pages[0].id)).onDesk(before.frame)
      desk.hand.command("a")
      desk.hand.press(.delete)
      #expect(desk.marks().count == 1)
      #expect(caret.insetBy(dx: -2, dy: -2).contains(try #require(desk.desk.typedCaret)))
      #expect(desk.model.options.text.size == 20)
      desk.hand.type("three")
      let after = try self.note(1, desk)
      #expect(after.size == 20 && after.frame.origin.x == before.frame.origin.x)
      #expect(after.frame.maxY == before.frame.maxY)
      // Taken back past its beginning it stays there as well.
      for _ in 0..<5 { desk.hand.command("z") }
      let there = try #require(desk.desk.typedCaret)
      #expect(caret.insetBy(dx: -2, dy: -2).contains(there))
    }
  }

  @Test("Beside a short text a new one begins, and before the first letter the place can be changed")
  func besideAShortText() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      desk.hand.click(desk.hand.onPage(0, 320, 172))
      desk.hand.type("Sam")
      let first = try self.note(0, desk).letterPlaces.caret(before: 0)
      #expect(abs(first.midY - (792 - 172)) < 3)
      desk.hand.click(desk.hand.onPage(0, 400, 172))
      desk.hand.type("Smith")
      #expect(desk.marks().compactMap(\.note?.text) == ["Sam", "Smith"])
      desk.hand.press(.escape)
      desk.hand.click(desk.hand.onPage(0, 372, 172))
      desk.hand.type("E")
      desk.hand.press(.escape)
      #expect(desk.marks().compactMap(\.note?.text) == ["Sam", "Smith", "E"])
      // Right behind the last letter one goes on with the same.
      desk.hand.click(desk.hand.onPage(0, 320 + 30, 172))
      desk.hand.type("!")
      #expect(desk.marks()[0].note?.text == "Sam!")
    }
  }

  @Test("Near the edge of the paper text begins where it was clicked, and stays one line")
  func nearTheEdge() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      let place = desk.hand.onPage(0, 560, 250)
      desk.hand.click(place)
      let start = desk.desk.view.convert(
        CGPoint(x: place.x, y: desk.hand.window.frame.height - place.y), from: nil)
      #expect(abs((desk.desk.typedCaret?.midX ?? 0) - start.x) < 3)
      desk.hand.type("9 June 1994")
      let note = try self.note(0, desk)
      #expect(note.frame.maxX <= 612 && note.frame.minX > 530 && note.frame.height < 25)
    }
  }

  @Test("Spaces alone leave nothing on the page, and nothing to undo")
  func onlySpaces() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      desk.hand.type(" ")
      desk.hand.press(.enter)
      desk.hand.press(.escape)
      #expect(desk.marks().isEmpty && !desk.model.packet.canUndo)
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      desk.hand.type("Word")
      desk.hand.press(.escape)
      desk.hand.click(desk.hand.onPage(0, 330, 180))
      desk.hand.command("a")
      desk.hand.type(" ")
      desk.hand.press(.escape)
      #expect(desk.marks().isEmpty)
      desk.hand.command("z")
      #expect(desk.marks().first?.note?.text == "Word")
    }
  }

  @Test("A click in a text that is partly cut by the edge of the window leaves the page alone")
  func clickingAtTheEdge() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      let height = desk.hand.window.frame.height
      // At the foot beside the tray.
      for (y, edge) in [(300.0, Measure.bar), (770, height)] {
        desk.scroll(0, y, to: 400)
        desk.hand.click(desk.hand.onPage(0, 30, y))
        desk.hand.type("Ask first")
        desk.hand.press(.escape)
        desk.scroll(0, y, to: edge)
        let before = desk.desk.scrolledTo
        desk.hand.click(desk.hand.onPage(0, 50, y) + CGPoint(x: 0, y: edge == height ? -3 : 3))
        desk.hand.wait { !desk.desk.isMoving }
        #expect(desk.model.typedText == "Ask first" && desk.desk.scrolledTo == before)
        // The next letter brings it into view.
        desk.hand.type("!")
        #expect(desk.desk.scrolledTo != before)
        desk.hand.press(.escape)
        desk.desk.scroll(to: .zero)
      }
    }
  }

  // MARK: How far it goes

  @Test("A text that is moved ends its lines where the paper ends there, until it is given a width")
  func movedTowardsTheEdge() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 300, 180))
      desk.hand.type("Please send the letter to the new address and not to the old one")
      let typed = try self.note(0, desk).frame
      #expect(abs(typed.maxX - 600) < 1 && typed.height > 25, "it is broken at the edge")
      desk.hand.press(.escape)
      desk.hand.drag(from: desk.hand.onPage(0, 320, 180), to: desk.hand.onPage(0, 60, 180))
      let moved = try self.note(0, desk).frame
      #expect(abs(moved.minX - 40) < 1 && abs(moved.maxY - typed.maxY) < 1 && moved.height < 25)
      #expect(desk.model.selectedMark == desk.marks()[0].id)
      desk.hand.click(desk.hand.onPage(0, 60, 180), clicks: 2)
      desk.hand.press(.right, flags: .command)
      desk.hand.type(", and write to me once you have done that. Thank you")
      let longer = try self.note(0, desk).frame
      #expect(abs(longer.maxX - 600) < 1 && longer.minX == moved.minX)

      // With a width of its own it keeps that wherever it goes.
      desk.hand.press(.escape)
      desk.model.select(desk.marks()[0].id)
      let dot = try desk.dot(.right)
      desk.hand.drag(from: dot, to: CGPoint(x: desk.hand.onPage(0, 240, 0).x, y: dot.y))
      let width = try self.note(0, desk).frame.width
      #expect(width < 210)
      desk.hand.drag(from: desk.hand.onPage(0, 60, 180), to: desk.hand.onPage(0, 180, 200))
      #expect(try self.note(0, desk).frame.width == width)
    }
  }

  @Test("A long text is as wide as the paper lets it be, and one that is longer is refused")
  func pastingALot() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 72, 140))
      @MainActor func paste(_ count: Int) throws {
        desk.hand.clipboard.clearContents()
        desk.hand.clipboard.setString(
          String(repeating: "word ", count: count), forType: .string)
        _ = try self.textView(desk).readSelection(from: desk.hand.clipboard)
      }
      try paste(600)
      let page = CGRect(origin: .zero, size: desk.pages[0].size)
      #expect(desk.model.typedText.count == 3_000)
      #expect(page.contains(try self.note(0, desk).frame))
      try paste(2_000)
      #expect(desk.model.typedText.count == 3_000)
      #expect(desk.model.message?.title == "There is no more room on this page.")
      // The same with larger letters. Smaller ones, and taking some away, are always possible.
      for _ in 0..<30 { desk.set { $0.text.size += 1 } }
      let frame = try self.note(0, desk).frame
      #expect(page.contains(frame) && frame.height > 400)
      let size = desk.model.options.text.size
      desk.set { $0.text.size -= 1 }
      #expect(desk.model.options.text.size == size - 1)
      desk.hand.press(.delete)
      #expect(desk.model.typedText.count == 2_999)
    }
  }

  @Test("A size that is changed press by press is one step to undo")
  func sizeIsOneStep() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      desk.hand.type("Big")
      desk.hand.settle(0.4)
      // The plus has no name of its own. It stands before the bold B.
      let bold = try #require(desk.hand.frame(of: "Bold"))
      for _ in 0..<6 { desk.hand.click(CGPoint(x: bold.minX - 34, y: bold.midY)) }
      #expect(try self.note(0, desk).size == 19)
      desk.hand.command("z")
      #expect(try self.note(0, desk).size == 13)
      desk.hand.type("ger")
      #expect(desk.model.typedText == "Bigger", "the keys still go to the text")
    }
  }

  @Test("What is typed stays in view when the page is large, and clear of the tray")
  func caretInView() async throws {
    try await Desk.work(.agreement) { desk in
      desk.desk.setZoom(2.4)
      desk.hand.waitUntilSharp()
      desk.take("t")
      @MainActor func isFree() -> Bool {
        guard let caret = desk.desk.typedCaret else { return false }
        let place = desk.desk.view.convert(caret, to: nil)
        let left = desk.hand.window.frame.width - Measure.margin
        return desk.desk.visible.contains(caret) && place.maxX < left
          && !desk.desk.covers().contains { $0.intersects(place) }
      }
      let height = desk.hand.window.frame.height
      desk.hand.click(CGPoint(x: 900, y: 400))
      for letter in "Please send the letter to the new address" {
        desk.hand.type(String(letter))
        #expect(isFree(), "after \(letter)")
      }
      desk.hand.press(.escape)
      desk.hand.settle(0.5)
      // Over the options, which lie over the tray.
      desk.hand.click(CGPoint(x: 640, y: height - 135))
      for line in ["one", "two", "three", "four"] {
        desk.hand.type(line)
        #expect(isFree(), "\(line)")
        desk.hand.press(.enter)
      }
    }
  }

  @Test("Going to a long blank shows where it begins")
  func longBlank() async throws {
    try await Desk.work(.form) { desk in
      desk.desk.setZoom(2.6)
      desk.hand.waitUntilSharp()
      desk.hand.scroll(0, across: 900)
      desk.hand.settle(0.2)
      desk.model.go(to: .blank(BlankPlace(page: desk.pages[0].id, blank: "address")))
      desk.hand.wait { !desk.desk.isMoving }
      let caret = try #require(desk.desk.typedCaret)
      #expect(desk.desk.visible.contains(caret))
    }
  }

  // MARK: The keys in it

  @Test("Shift and the arrow keys take back what they selected too much")
  func selectingBackwards() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      for (index, line) in ["one", "one", "one"].enumerated() {
        if index > 0 { desk.hand.press(.enter) }
        desk.hand.type(line)
      }
      let view = try self.textView(desk)
      desk.hand.press(.up)
      desk.hand.press(.left)
      #expect(view.selectedRange() == NSRange(location: 6, length: 0))
      desk.hand.press(.down, flags: .shift)
      #expect(view.selectedRange() == NSRange(location: 6, length: 4))
      desk.hand.press(.up, flags: .shift)
      #expect(view.selectedRange() == NSRange(location: 6, length: 0))
      desk.hand.press(.up, flags: .shift)
      desk.hand.press(.left, flags: .shift)
      #expect(view.selectedRange() == NSRange(location: 1, length: 5))
      desk.hand.press(.right, flags: .shift)
      desk.hand.press(.right, flags: [.shift, .option])
      #expect(view.selectedRange() == NSRange(location: 3, length: 3))
      // The same after a drag from the right to the left.
      let places = try self.note(0, desk).letterPlaces
      @MainActor func at(_ index: Int) -> CGPoint {
        let caret = places.caret(before: index)
        return desk.hand.onPage(0, caret.midX, 792 - caret.midY)
      }
      desk.hand.drag(from: at(7), to: at(5))
      desk.hand.press(.left, flags: .shift)
      #expect(view.selectedRange() == NSRange(location: 4, length: 3))
      desk.hand.click(at(1))
      desk.hand.click(at(6), flags: .shift)
      #expect(view.selectedRange() == NSRange(location: 1, length: 5))
    }
  }

  @Test("The ends of a line are where it is broken on the page")
  func endsOfALine() async throws {
    try await Desk.work(.form) { desk in
      desk.hand.click(desk.hand.onPage(0, 100, 320))
      let words =
        "He is afraid of the vacuum cleaner and of the neighbour’s dog, but only in the evening when it is dark, "
      desk.hand.type(words + "and never of the cat that lives two doors down the lane")
      let view = try self.textView(desk)
      let low = try #require(desk.desk.typedCaret)
      desk.hand.press(.left, flags: .command)
      let start = view.selectedRange().location
      #expect(start > 40 && desk.desk.typedCaret?.minY == low.minY)
      desk.hand.press(.up, flags: .command)
      desk.hand.press(.right, flags: .command)
      #expect(abs(view.selectedRange().location - start) <= 1)
      #expect((desk.desk.typedCaret?.minY ?? 0) < low.minY)
    }
  }

  @Test("Only what is typed gets on the page, and nothing that macOS guesses")
  func noGuesses() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      let view = try self.textView(desk)
      #expect(view.inlinePredictionType == .no)
      if #available(macOS 15, *) { #expect(view.mathExpressionCompletionType == .no) }
    }
  }

  @Test("The caret is hidden while the keys go to another window")
  func caretInAnotherWindow() async throws {
    try await Desk.work(.form) { desk in
      desk.hand.click(desk.hand.onPage(0, 150, 115))
      desk.hand.type("Nora")
      desk.hand.scroll(300)
      desk.hand.settle(0.2)
      let window = try #require(desk.hand.window as? DocumentWindow)
      let there = desk.desk.scrolledTo
      // The window behaves as if it had the keys, until it doesn't.
      window.isWorkedUnseen = false
      NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
      #expect(desk.desk.typedCaret == nil)
      window.isWorkedUnseen = true
      NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
      #expect(desk.desk.typedCaret != nil && desk.desk.scrolledTo == there)
    }
  }

  @Test("A capital begins a word and picks up no tool")
  func capitals() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.type("Sam")
      #expect(desk.model.tool == .text && desk.model.sheet == nil)
    }
  }

  // MARK: The pointer

  @Test("A selection in a long text goes on while the hand is still at the edge of the window")
  func selectingPastTheEdge() async throws {
    try await Desk.work(.agreement) { desk in
      desk.desk.setZoom(2)
      desk.hand.waitUntilSharp()
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 200, 180))
      desk.hand.clipboard.clearContents()
      desk.hand.clipboard.setString(
        (1...40).map { "line \($0)" }.joined(separator: "\n"), forType: .string)
      let view = try self.textView(desk)
      _ = view.readSelection(from: desk.hand.clipboard)
      desk.hand.press(.up, flags: .command)
      desk.hand.settle(0.2)
      let start = desk.desk.scrolledTo.y
      let caret = try self.note(0, desk).letterPlaces.caret(before: 0)
      let from = desk.hand.onPage(0, caret.midX, 792 - caret.midY)
      let foot = CGPoint(x: from.x, y: desk.hand.window.frame.height - 2)
      desk.hand.mouse(.leftMouseDown, from)
      for step in 1...10 {
        let t = CGFloat(step) / 10
        desk.hand.mouse(
          .leftMouseDragged, CGPoint(x: from.x, y: from.y + (foot.y - from.y) * t))
      }
      let before = view.selectedRange().length
      desk.hand.settle(0.5)
      #expect(desk.desk.scrolledTo.y > start + 50 && view.selectedRange().length > before)
      desk.hand.press(.escape)
      #expect(desk.model.typing != nil && view.selectedRange().length == 0)
      let there = desk.desk.scrolledTo.y
      desk.hand.settle(0.3)
      #expect(desk.desk.scrolledTo.y == there)
      desk.hand.mouse(.leftMouseUp, foot)
    }
  }

  @Test("A click with the other button on something else ends typing")
  func otherButtonEndsTyping() async throws {
    try await Desk.work(.agreement) { desk in
      let box = Mark.box(CGRect(x: 400, y: 560, width: 60, height: 40))
      desk.model.add(box, to: desk.pages[0].id)
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      desk.hand.type("Hello")
      _ = desk.hand.menu(at: desk.hand.onPage(0, 400, 210))
      #expect(desk.model.selectedMark == box.id && desk.model.typing == nil)
      desk.hand.press(.delete)
      #expect(desk.marks().compactMap(\.note?.text) == ["Hello"] && desk.marks().count == 1)
    }
  }

  @Test("The arrow keys don't push a highlight off its words")
  func highlightStays() async throws {
    try await Desk.work(.agreement) { desk in
      desk.readWords()
      desk.hand.click(desk.hand.onPage(0, 205, 526), clicks: 2)
      desk.hand.command("h", .shift)
      let before = desk.marks()
      desk.hand.click(desk.hand.onPage(0, 205, 526))
      #expect(desk.model.selectedMark == before.first?.id)
      desk.hand.press(.right)
      desk.hand.press(.down)
      #expect(desk.marks() == before)
    }
  }
}
