import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

extension WindowTests {
  private func textView(_ desk: Desk) throws -> TypingView {
    try #require(desk.hand.window.firstResponder as? TypingView)
  }

  // MARK: Text

  @Test("Text is typed on the page itself, where it was clicked")
  func typing() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      #expect(desk.marks().isEmpty, "nothing is on the page before something is typed")
      #expect(desk.desk.typedCaret != nil)
      desk.hand.type("Who keeps the keys?")
      guard case .text(let note) = desk.marks().first?.kind else {
        return #expect(Bool(false), "there is no text")
      }
      #expect(note.text == "Who keeps the keys?")
      #expect(abs(note.frame.minX - 320) < 0.5)
      // The first line is level with the click.
      #expect(abs(note.letterPlaces.caret(before: 0).midY - (792 - 180)) < 5)
      desk.hand.press(.escape)
      #expect(desk.model.typing == nil && desk.model.tool == .text)
      #expect(desk.desk.typedCaret == nil)
    }
  }

  @Test("The caret stands exactly where the letters end")
  func caret() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      desk.hand.type("Millimetre")
      guard case .text(let note) = desk.marks().first?.kind else { return }
      let sheet = try #require(desk.desk.sheet(of: desk.pages[0].id))
      let end = sheet.onDesk(note.letterPlaces.caret(before: 10))
      let caret = try #require(desk.desk.typedCaret)
      #expect(abs(caret.midX - end.midX) < 0.01 && abs(caret.midY - end.midY) < 0.01)
      desk.hand.press(.left)
      desk.hand.press(.left)
      let before = sheet.onDesk(note.letterPlaces.caret(before: 8))
      #expect(abs((desk.desk.typedCaret?.midX ?? 0) - before.midX) < 0.01)
    }
  }

  @Test("Selecting, replacing and going through words works with the usual keys")
  func selecting() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      desk.hand.type("one two three")
      let view = try textView(desk)
      desk.hand.press(.left, flags: [.option, .shift])
      #expect(view.selectedRange() == NSRange(location: 8, length: 5))
      desk.hand.type("four")
      #expect(desk.model.typedText == "one two four")
      view.selectAll(nil)
      #expect(view.selectedRange().length == 12)
      desk.hand.press(.delete)
      #expect(desk.model.typedText.isEmpty && desk.marks().isEmpty)
      desk.hand.type("again")
      #expect(desk.marks().count == 1)
    }
  }

  /// Nobody can ask a clipboard whether what is on it may go to other devices. But every way to copy has to go through
  /// the one function that says that it may not.
  @Test("What is copied and cut while typing stays on this Mac, like everything else that is copied")
  func copying() async throws {
    try await Desk.work(.agreement) { desk in
      let everyones = NSPasteboard.general.changeCount
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      desk.hand.type("one two three")
      desk.hand.press(.left, flags: [.option, .shift])
      desk.hand.command("c")
      #expect(desk.hand.clipboard.string(forType: .string) == "three" && desk.model.typedText == "one two three")
      desk.hand.press(.left, flags: [.option, .shift])
      desk.hand.command("x")
      #expect(desk.hand.clipboard.string(forType: .string) == "two three" && desk.model.typedText == "one ")
      // With nothing selected, what was copied stays.
      let view = try textView(desk)
      for action in [#selector(NSText.copy(_:)), #selector(NSText.cut(_:))] {
        #expect(Application.copies(action, in: view))
      }
      #expect(desk.hand.clipboard.string(forType: .string) == "two three" && desk.model.typedText == "one ")
      #expect(NSPasteboard.general.changeCount == everyones)
    }
  }

  @Test("Clicks and drags find the letters under them")
  func clicking() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      desk.hand.type("Who keeps the keys?")
      guard case .text(let note) = desk.marks().first?.kind else { return }
      @MainActor func place(_ index: Int) -> CGPoint {
        let caret = note.letterPlaces.caret(before: index)
        return desk.hand.onPage(0, caret.midX, 792 - caret.midY)
      }
      let view = try textView(desk)
      desk.hand.click(place(4))
      #expect(view.selectedRange() == NSRange(location: 4, length: 0))
      desk.hand.drag(from: place(4), to: place(9))
      #expect(view.selectedRange() == NSRange(location: 4, length: 5))
      desk.hand.click(place(11), clicks: 2)
      #expect((view.string as NSString).substring(with: view.selectedRange()) == "the")
    }
  }

  @Test("A dead key shows what it is waiting with, and then the letter")
  func deadKeys() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      desk.hand.type("caf")
      let view = try textView(desk)
      // This is what macOS does between the two keys.
      view.setMarkedText(
        "´", selectedRange: NSRange(location: 1, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
      #expect(view.hasMarkedText() && desk.model.typedText == "caf´")
      view.insertText("é", replacementRange: NSRange(location: NSNotFound, length: 0))
      #expect(!view.hasMarkedText() && desk.model.typedText == "café")
      // An input method asks where its window should go.
      let place = view.firstRect(
        forCharacterRange: NSRange(location: 3, length: 1), actualRange: nil)
      #expect(place.height > 5 && desk.hand.window.frame.contains(place))
    }
  }

  @Test("Undo takes typing back in pieces, with the caret where it happened")
  func undoTyping() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      desk.hand.type("one two three")
      let view = try textView(desk)
      desk.hand.command("z")
      #expect(desk.model.typedText == "one two " && view.string == "one two ")
      #expect(view.selectedRange().location == 8)
      desk.hand.command("z")
      desk.hand.command("z")
      #expect(view.string.isEmpty && desk.marks().isEmpty)
      desk.hand.command("z", .shift)
      desk.hand.command("z", .shift)
      #expect(view.string == "one two ")
      desk.hand.type("four")
      #expect(desk.model.typedText == "one two four")
    }
  }

  @Test("Letters don't move when typing ends")
  func nothingMoves() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      desk.hand.type("Will it stay?")
      let snapshot = try Snapshot()
      let layer = desk.desk.pageLayers[desk.pages[0].id]?.paper
      #expect(layer != nil)
      @MainActor func picture() throws -> [UInt8] {
        let place = desk.hand.onPage(0, 318, 168)
        // Up to just before the caret.
        return try snapshot.picture(of: desk.hand.window, scale: 2).pixels(
          in: CGRect(x: place.x * 2, y: place.y * 2, width: 130, height: 50))
      }
      let during = try picture()
      #expect(during.contains { $0 < 120 }, "there are letters in the picture")
      desk.hand.press(.escape)
      desk.hand.settle(0.3)
      let after = try picture()
      #expect(during == after)
    }
  }

  @Test("Text goes on in the next line, and the keys up and down follow it")
  func lines() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      desk.hand.type("first line")
      desk.hand.press(.enter)
      desk.hand.type("second")
      #expect(desk.model.typedText == "first line\nsecond")
      let view = try textView(desk)
      desk.hand.press(.up)
      #expect((4...10).contains(view.selectedRange().location))
      desk.hand.press(.down)
      #expect(view.selectedRange().location > 11)
    }
  }

  @Test("Double-clicking text edits it again, whatever is in hand")
  func editingAgain() async throws {
    try await Desk.work(.agreement) { desk in
      let page = desk.pages[0]
      desk.model.add(.text("Old words", at: CGPoint(x: 300, y: 600), on: page), to: page.id)
      desk.model.choose(nil)
      desk.hand.click(desk.hand.onPage(0, 320, 199), clicks: 2)
      #expect(desk.model.typing?.mark == desk.marks()[0].id)
      desk.hand.type("!")
      #expect(desk.marks().count == 1 && desk.model.typedText.contains("!"))
    }
  }

  @Test("The size and colour of text can be changed while it is typed")
  func textStyle() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      desk.hand.type("Big")
      var options = desk.model.options
      options.text.size = 24
      options.text.colour = .blue
      desk.model.setOptions(options)
      let mark = try #require(desk.marks().first)
      guard case .text(let note) = mark.kind else { return }
      #expect(note.size == 24 && mark.ink == .blue && desk.model.typing != nil)
      desk.hand.type("ger")
      #expect(desk.model.typedText == "Bigger")
    }
  }

  // MARK: Blanks

  @Test("Tab goes through the blanks in order, and back, and round")
  func tabOrder() async throws {
    try await Desk.work(.form) { desk in
      let order = [
        "name", "phone", "address", "city", "postcode", "animal", "born", "cat", "dog", "more",
      ]
      for blank in order + ["name"] {
        desk.hand.press(.tab)
        #expect(desk.model.activeBlank?.blank == blank)
        #expect(desk.desk.margin.active?.hasSuffix(blank) == true)
      }
      desk.hand.press(.backTab)
      #expect(desk.model.activeBlank?.blank == "more")
    }
  }

  @Test("One letter goes in each square, in its middle, without spaces")
  func squares() async throws {
    try await Desk.work(.form) { desk in
      let place = BlankPlace(page: desk.pages[0].id, blank: "postcode")
      desk.model.goToBlank(place)
      desk.hand.type("PE4 7LN")
      let answer = try #require(desk.model.answer(in: place)?.answer)
      #expect(answer.value == "PE4 7LN")
      guard case .letters(let runs, _, _) = answer.place else { return }
      #expect(runs.map(\.text) == ["P", "E", "4", "7", "L", "N"])
      let cells = try #require(desk.model.blank(at: place)?.cells)
      for (run, cell) in zip(runs, cells) {
        #expect(cell.contains(run.origin))
      }
      // There is no seventh square.
      desk.hand.type("X")
      #expect(desk.model.typedText == "PE4 7LN")
    }
  }

  @Test("A suggestion fits while it begins with what was typed, and goes on to the next blank")
  func suggestions() async throws {
    try await Desk.work(.form) { desk in
      let city = BlankPlace(page: desk.pages[0].id, blank: "city")
      let blank = try #require(desk.model.blank(at: city))
      desk.model.goToBlank(city)
      #expect(desk.model.suggestion(for: blank, at: city) == "Port Ellery")
      desk.hand.type("port e")
      #expect(desk.model.suggestion(for: blank, at: city) == "Port Ellery")
      desk.hand.type("x")
      #expect(desk.model.suggestion(for: blank, at: city) == nil)
      desk.hand.press(.delete)
      // The button of the note in the margin.
      desk.hand.settle(0.5)
      desk.hand.click(CGPoint(x: 1238, y: desk.hand.onPage(0, 0, 207).y))
      #expect(desk.model.answer(in: city)?.answer?.value == "Port Ellery")
      #expect(desk.model.activeBlank?.blank == "postcode")
    }
  }

  @Test("Only one of two boxes that answer one question is ticked")
  func ticks() async throws {
    try await Desk.work(.form) { desk in
      desk.hand.click(desk.hand.onPage(0, 468, 267))
      #expect(desk.marks().compactMap { $0.answer?.blank } == ["cat"])
      #expect(desk.model.waitingCount == 8, "the question is still in hand")
      desk.hand.click(desk.hand.onPage(0, 518, 267))
      #expect(desk.marks().compactMap { $0.answer?.blank } == ["dog"])
      desk.hand.press(.escape)
      #expect(desk.model.waitingCount == 7)
      // Both changes were one click, and are one step.
      desk.hand.command("z")
      #expect(desk.marks().compactMap { $0.answer?.blank } == ["cat"])
    }
  }

  @Test("Delete only empties a blank. That it isn't one is said in its menu, and can be put back")
  func ignoring() async throws {
    try await Desk.work(.form) { desk in
      desk.hand.press(.tab)
      desk.hand.type("Nora")
      for _ in 0..<9 { desk.hand.press(.delete, isHeld: true) }
      #expect(desk.model.typedText.isEmpty && desk.model.typing != nil)
      #expect(desk.model.waitingCount == 8 && desk.model.message == nil)
      desk.hand.press(.escape)
      // The box is lit, and Delete leaves that as well.
      desk.model.goToBlank(BlankPlace(page: desk.pages[0].id, blank: "cat"))
      desk.hand.press(.delete)
      #expect(desk.model.waitingCount == 8)
      desk.hand.press(.escape)

      let place = desk.hand.onPage(0, 100, 115)
      for _ in 0..<2 {
        let menu = try #require(desk.hand.menu(at: place))
        #expect(menu.items.first?.title == "Not a Blank")
        menu.performActionForItem(at: 0)
        #expect(desk.model.waitingCount == 7 && desk.model.message?.action == "Put back")
        desk.model.answerMessage()
        #expect(desk.model.waitingCount == 8)
      }
      // Long after that, a click there with Fill brings it back.
      desk.hand.menu(at: place)?.performActionForItem(at: 0)
      desk.model.endMessage(nil)
      desk.hand.click(place)
      #expect(desk.model.waitingCount == 8 && desk.model.typing != nil)
    }
  }

  @Test("A click where no blank was found makes one to write in")
  func addingBlanks() async throws {
    try await Desk.work(.statement) { desk in
      desk.take("f")
      desk.hand.click(desk.hand.onPage(0, 100, 650))
      #expect(desk.hand.wait { desk.model.typing != nil })
      desk.hand.type("Paid")
      let mark = try #require(desk.marks().first)
      #expect(mark.answer?.value == "Paid")
      #expect(abs(mark.frame.minX - 100) < 1)
      desk.hand.press(.escape)
      desk.model.turnPages([desk.pages[0].id])
      let blank = try #require(desk.model.blanks(on: desk.pages[0].id).first)
      #expect(blank.area.isNear(desk.marks()[0].frame), "the blank turned with the page")
    }
  }

  @Test("On a page that was turned, letters still stand in the blank")
  func turnedPage() async throws {
    try await Desk.work(.form) { desk in
      desk.model.turnPages([desk.pages[0].id])
      #expect(desk.hand.wait { desk.model.blanks[desk.pages[0].id]?.first?.area.width == 22 })
      let place = BlankPlace(page: desk.pages[0].id, blank: "name")
      desk.model.goToBlank(place)
      desk.hand.type("Nora Ellis")
      let mark = try #require(desk.model.answer(in: place))
      guard case .letters(let runs, _, let angle) = try #require(mark.answer).place else { return }
      #expect(abs(angle + .pi / 2) < 0.001)
      #expect(mark.frame.insetBy(dx: -1, dy: -1).contains(runs[0].origin))
      let caret = try #require(desk.desk.typedCaret)
      #expect(caret.width > caret.height, "the caret lies down with the letters")
    }
  }

  // MARK: Looking elsewhere

  @Test("Whoever scrolls away while typing stays there until the next letter")
  func lookingElsewhere() async throws {
    try await Desk.work(.form) { desk in
      desk.hand.click(desk.hand.onPage(0, 150, 115))
      desk.hand.type("Nor")
      desk.hand.scroll(230)
      desk.hand.settle(0.2)
      let away = desk.desk.scrolledTo.y
      #expect(away > 150)
      // The notes pass under the pointer while the page is scrolled.
      for (place, _) in desk.model.allBlanks {
        desk.model.point(to: .blank(place))
        desk.hand.settle(0.02)
      }
      desk.model.point(to: nil)
      desk.hand.settle(0.2)
      #expect(desk.desk.scrolledTo.y == away)
      #expect(desk.model.typing != nil)
      desk.hand.type("a")
      desk.hand.settle(0.2)
      #expect(desk.desk.scrolledTo.y < away)
      #expect(desk.marks().first?.answer?.value == "Nora")
    }
  }

  @Test("Bare paper is no blank, and a click on it puts the caret away")
  func barePaper() async throws {
    try await Desk.work(.form) { desk in
      let count = desk.model.allBlanks.count
      desk.hand.click(desk.hand.onPage(0, 150, 115))
      desk.hand.settle(0.1)
      #expect(desk.model.typing != nil)
      desk.hand.click(desk.hand.onPage(0, 300, 600))
      desk.hand.settle(0.2)
      #expect(desk.model.typing == nil)
      #expect(desk.model.activeBlank == nil)
      #expect(desk.model.allBlanks.count == count)
    }
  }

  @Test("A blank that was added and left empty is gone, and one with something in it stays")
  func leftEmpty() async throws {
    try await Desk.work(.statement) { desk in
      desk.take("f")
      let count = desk.model.allBlanks.count
      desk.hand.click(desk.hand.onPage(0, 120, 600))
      desk.hand.wait { desk.model.activeBlank != nil }
      #expect(desk.model.allBlanks.count == count + 1)
      desk.hand.press(.escape)
      desk.hand.settle(0.1)
      #expect(desk.model.allBlanks.count == count)
      desk.hand.click(desk.hand.onPage(0, 120, 600))
      desk.hand.wait { desk.model.activeBlank != nil }
      desk.hand.type("Paid")
      desk.hand.press(.escape)
      desk.hand.settle(0.1)
      #expect(desk.model.allBlanks.count == count + 1)
      // Undone and done again, it can still be gone back to.
      desk.model.undo()
      desk.model.redo()
      #expect(desk.model.allBlanks.count == count + 1)
      #expect(desk.marks().contains { $0.answer?.value == "Paid" })
    }
  }

  @Test("The first click on a window behind others puts the caret in a blank, and does nothing else")
  func firstClick() async throws {
    try await Desk.work(.form) { desk in
      @MainActor func takes(_ x: CGFloat, _ y: CGFloat) -> Bool {
        let place = desk.hand.onPage(0, x, y)
        let window = desk.hand.window
        let event = NSEvent.mouseEvent(
          with: .leftMouseDown, location: CGPoint(x: place.x, y: window.frame.height - place.y),
          modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
          eventNumber: 0, clickCount: 1, pressure: 1)
        return desk.desk.view.acceptsFirstMouse(for: event)
      }
      #expect(takes(150, 115))
      // Ticks change the document, and so would a tool.
      #expect(!takes(468, 267))
      #expect(!takes(300, 600))
      desk.take("d")
      #expect(!takes(150, 115))
    }
  }
}
