import AppKit
import DeskKit
import MarginCore
import MarginUI
import PrivateStore
import Testing

@testable import MarginApp

/// Going through a form with the keyboard, and what is written in its blanks.
extension WindowTests {
  @Test("With Fill in hand, the margin says that it is looking for blanks, and that there are none")
  func noBlanks() async throws {
    try await Desk.report(5) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let words = Words.current.margin
      hand.settle(0.3)
      #expect(model.head.detail == "", "nobody has asked")
      #expect(hand.press("Fill in"))
      #expect(hand.wait { model.head.title == words.noBlanks } && model.head.detail == words.clickToWrite)
      // As on a scan, where it takes a second for a page.
      model.lookedThrough = [desk.pages[0].id]
      #expect(model.head.detail == "", "it is too soon to say anything")
      model.looksForBlanks = true
      #expect(model.head.detail == words.looksForBlanks)
      (model.lookedThrough, model.looksForBlanks) = ([], false)
      hand.click(hand.onPage(0, 300, 60))
      #expect(hand.wait { model.activeBlank != nil } && model.head.title != words.noBlanks, "now there is one")
      hand.press(.escape)
      #expect(hand.press("Draw") && model.head.detail == "")
    }
  }

  private func place(_ blank: String, _ desk: Desk) -> BlankPlace {
    BlankPlace(page: desk.pages[0].id, blank: blank)
  }

  private func value(_ blank: String, _ desk: Desk) -> String? {
    desk.model.answer(in: place(blank, desk))?.answer?.value
  }

  // MARK: From blank to blank

  @Test("A press on Fill in right after the app took it in hand by itself keeps it, and the next one puts it down")
  func firstPressKeepsIt() async throws {
    try await Desk.work(.form) { desk in
      let (hand, model) = (desk.hand, desk.model)
      #expect(hand.wait(20) { model.tool == .fill })
      #expect(hand.press("Fill in") && model.tool == .fill)
      hand.settle(NSEvent.doubleClickInterval + 0.1)
      #expect(hand.press("Fill in") && model.tool == nil)
      // Whoever has taken it puts it down with the next press.
      hand.settle(NSEvent.doubleClickInterval + 0.1)
      #expect(hand.press("Fill in") && model.tool == .fill)
      hand.settle(NSEvent.doubleClickInterval + 0.1)
      #expect(hand.press("Fill in") && model.tool == nil)
    }
    // And whoever has worked with it already.
    try await Desk.work(.form) { desk in
      let (hand, model) = (desk.hand, desk.model)
      #expect(hand.wait(20) { model.tool == .fill })
      hand.press(.tab)
      #expect(model.activeBlank != nil)
      hand.press(.escape)
      #expect(model.tool == .fill && model.activeBlank == nil)
      #expect(hand.press("Fill in") && model.tool == nil)
    }
  }

  @Test("Tab goes to what waits, round and round, and Shift-Tab back one blank")
  func tabOrder() async throws {
    try await Desk.work(.form) { desk in
      let order = ["name", "phone", "address", "city", "postcode", "animal", "born", "cat", "dog"]
      for blank in order + ["name"] {
        desk.hand.press(.tab)
        #expect(desk.model.activeBlank?.blank == blank)
        #expect(desk.desk.margin.active?.hasSuffix(blank) == true)
      }
      desk.hand.press(.tab)
      desk.hand.press(.backTab)
      #expect(desk.model.activeBlank?.blank == "name")
      desk.hand.type("Nora Ellis")
      desk.hand.press(.tab)
      desk.hand.press(.backTab)
      #expect(desk.model.activeBlank?.blank == "name", "back to what was written")
      desk.hand.press(.backTab)
      #expect(desk.model.activeBlank == nil && desk.model.typing == nil, "nothing is before it")
    }
  }

  @Test("With one thing left Tab goes to it, and then the keyboard leaves the paper")
  func tabToTheLast() async throws {
    try await Desk.work(.form) { desk in
      for blank in ["name", "phone", "address", "city"] {
        desk.model.write("x", in: self.place(blank, desk))
      }
      for blank in ["postcode", "born"] { desk.model.write("1", in: self.place(blank, desk)) }
      desk.model.toggleTick(self.place("dog", desk))
      #expect(desk.desk.margin.head.title == "One thing left")
      desk.hand.press(.tab)
      #expect(desk.model.activeBlank?.blank == "animal")
      desk.hand.type("Olive")
      desk.hand.press(.tab)
      #expect(desk.model.typing == nil && desk.model.activeBlank == nil)
      #expect(desk.desk.margin.head.title == "One line still empty" && desk.isInStrip, "which nobody has to fill in")
      // And from the paper it goes on at once when nothing waits.
      desk.hand.press(.backTab)
      #expect(desk.isOnPaper)
      desk.hand.press(.tab)
      #expect(desk.model.activeBlank == nil && desk.isInStrip)
    }
  }

  @Test("Return goes on to the next blank, never ticks or signs, and ends after the last")
  func returnGoesOn() async throws {
    try await Desk.work(.form) { desk in
      desk.hand.click(desk.hand.onPage(0, 300, 267))
      desk.hand.type("14052019")
      for blank in ["cat", "dog", "more"] {
        desk.hand.press(.enter)
        #expect(desk.model.activeBlank?.blank == blank)
      }
      #expect(desk.marks().count == 1, "no box is ticked")
      // In the large blank it begins a new line.
      desk.hand.type("Allergic to nuts")
      let caret = try #require(desk.desk.typedCaret)
      desk.hand.press(.enter)
      #expect((desk.desk.typedCaret?.minY ?? 0) > caret.minY + 10)
      desk.hand.type("Bites")
      #expect(self.value("more", desk) == "Allergic to nuts\nBites")
      desk.hand.press(.up)
      #expect((desk.desk.typedCaret?.minY ?? 0) == caret.minY)
      desk.hand.press(.down)
      desk.hand.press(.enter)
      #expect(self.value("more", desk) == "Allergic to nuts\nBites", "there is no third line")
    }
    try await Desk.work(.statement) { desk in
      desk.take("f")
      desk.hand.click(desk.hand.onPage(0, 100, 650))
      #expect(desk.hand.wait { desk.model.typing != nil })
      desk.hand.type("Paid")
      desk.hand.press(.enter)
      #expect(desk.model.typing == nil && desk.marks().count == 1)
    }
  }

  @Test("Space ticks a box once, however long it is held, and after a click it turns the page")
  func spaceOnABox() async throws {
    try await Desk.work(.form) { desk in
      // A note leads there, wherever the keyboard was.
      desk.hand.click(Desk.small(0))
      #expect(desk.isInStrip)
      desk.model.go(to: .blank(self.place("cat", desk)))
      #expect(desk.isOnPaper)
      for isHeld in [false, true, true, true] {
        desk.hand.key(" ", code: 49, isHeld: isHeld)
      }
      #expect(self.value("cat", desk) != nil)
      desk.hand.press(.escape)
      desk.hand.click(desk.hand.onPage(0, 518, 267))
      #expect(self.value("dog", desk) != nil)
      desk.hand.key(" ", code: 49)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(self.value("dog", desk) != nil && desk.desk.scrolledTo.y > 100)
    }
  }

  @Test("Tab goes on from a text, too")
  func tabFromText() async throws {
    try await Desk.work(.form) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 100, 500))
      desk.hand.type("Hello")
      desk.hand.press(.tab)
      #expect(desk.marks().first?.note?.text == "Hello")
      #expect(desk.model.activeBlank?.blank == "name")
    }
    try await Desk.work(.statement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 100, 560))
      desk.hand.type("Hello")
      desk.hand.press(.tab)
      #expect(desk.model.typing == nil && desk.marks().first?.note?.text == "Hello")
      #expect(desk.hand.window.firstResponder !== desk.desk.view, "the keyboard goes on")
      desk.hand.click(desk.hand.onPage(0, 30, 450))
      #expect(desk.desk.typedCaret != nil, "and a click brings it back")
    }
  }

  @Test("A line the margin leads to is signed by a click, also with another tool in hand")
  func signingAfterANote() async throws {
    try await Desk.work(.agreement, hasSignature: true) { desk in
      desk.take("t")
      desk.model.go(to: .blank(BlankPlace(page: desk.pages[1].id, blank: "tenant")))
      desk.hand.wait { !desk.desk.isMoving }
      desk.hand.click(desk.hand.onPage(1, 430, 620))
      #expect(
        desk.marks(1).first?.isSignature == true && desk.model.typing == nil,
        "\(desk.marks(1).count) marks, \(String(describing: desk.model.sheet)), \(desk.model.signers.waiting), read \(desk.model.blanks[desk.pages[1].id]?.count ?? -1), in hand \(String(describing: desk.model.activeBlank))"
      )
    }
  }

  // MARK: Blanks that aren't

  @Test("Delete never takes a blank away. Its menu does, and then it can be had back")
  func notABlank() async throws {
    try await Desk.work(.form) { desk in
      desk.hand.press(.tab)
      desk.hand.type("Sma")
      for count in 0..<6 { desk.hand.press(.delete, isHeld: count > 0) }
      #expect(desk.model.typedText.isEmpty && desk.model.typing != nil)
      #expect(desk.model.waitingCount == 8 && desk.model.activeBlank?.blank == "name")
      desk.hand.type("Sam")
      #expect(self.value("name", desk) == "Sam" && desk.model.sheet == nil)
      desk.hand.press(.escape)
      // A box that is lit stays as well.
      desk.model.goToBlank(self.place("cat", desk))
      desk.hand.press(.delete)
      #expect(desk.model.waitingCount == 7 && desk.model.message == nil)
      desk.hand.press(.escape)

      @MainActor func choose(_ x: CGFloat, _ y: CGFloat) throws {
        let menu = try #require(desk.hand.menu(at: desk.hand.onPage(0, x, y)))
        let index = menu.indexOfItem(withTitle: "Not a Blank")
        try #require(index >= 0)
        menu.performActionForItem(at: index)
      }
      #expect(
        desk.hand.menu(at: desk.hand.onPage(0, 150, 115))?.item(withTitle: "Not a Blank") == nil,
        "something is written in it")
      try choose(450, 115)
      try choose(100, 207)
      #expect(desk.model.waitingCount == 5)
      #expect(desk.model.message == nil, "one sees that they are gone")
      desk.hand.command("z")
      #expect(desk.model.waitingCount == 6)
      #expect(desk.model.blank(at: self.place("city", desk)) != nil)
      #expect(desk.model.blank(at: self.place("phone", desk)) == nil)
      // And later a click with Fill has the same effect.
      desk.hand.click(desk.hand.onPage(0, 450, 115))
      #expect(desk.model.activeBlank?.blank == "phone" && desk.model.waitingCount == 7)

      // The text view that lies over an empty blank offers it as well.
      #expect(desk.hand.window.firstResponder is TypingView)
      let menu = desk.hand.menu(at: desk.hand.onPage(0, 450, 115))
      #expect(menu?.items.first?.title == "Not a Blank" && menu?.item(withTitle: "Paste") != nil)
    }
  }

  @Test("Not a Blank is a step of Undo like any other, also for a blank someone made")
  func undoingNotABlank() async throws {
    try await Desk.work(.form) { desk in
      let (model, hand) = (desk.model, desk.hand)
      let name = self.place("name", desk)
      hand.click(hand.onPage(0, 150, 115))
      hand.type("Nora")
      model.ignore(self.place("phone", desk))
      #expect(hand.menuItems.contains { hand.isEnabled($0) && $0.title == "Undo Not Needed" })
      #expect(model.blank(at: self.place("phone", desk)) == nil)
      // Something else was done since, so a click with Fill in does it as a step of its own.
      model.goToBlank(self.place("city", desk))
      hand.type("Port")
      hand.click(hand.onPage(0, 450, 115))
      #expect(model.blank(at: self.place("phone", desk)) != nil && model.packet.undoName == "Put Back Blank")
      for _ in 0..<2 { hand.command("z") }
      #expect(self.value("city", desk) == nil && model.blank(at: self.place("phone", desk)) == nil)
      hand.command("z")
      #expect(model.blank(at: self.place("phone", desk)) != nil && self.value("name", desk) == "Nora")
      hand.command("z")
      #expect(model.answer(in: name) == nil && !model.packet.canUndo)
      for _ in 0..<4 { hand.command("Z", .shift) }
      #expect(model.blank(at: self.place("phone", desk)) != nil && self.value("city", desk) == "Port")
      #expect(!model.packet.canRedo)
    }
    try await Desk.work(.statement) { desk in
      let model = desk.model
      desk.take("f")
      desk.hand.click(desk.hand.onPage(0, 100, 650))
      #expect(desk.hand.wait { model.typing != nil })
      let own = try #require(model.activeBlank)
      // What was undone needs its blank, so it stays although it is empty.
      desk.hand.type("Paid")
      desk.hand.command("z")
      desk.hand.press(.escape)
      #expect(model.blank(at: own) != nil)
      model.ignore(own)
      #expect(model.blank(at: own) == nil && model.packet.undoName == "Not Needed")
      desk.hand.command("z")
      #expect(model.blank(at: own) != nil)
      desk.hand.command("Z", .shift)
      #expect(model.blank(at: own) == nil && model.blankChanges == WorkState.Blanks())
    }
  }

  @Test("Words written on a line with Text fill it")
  func textInABlank() async throws {
    try await Desk.work(.form) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 60, 124))
      desk.hand.type("Nora Ellis")
      #expect(desk.model.waitingCount == 7)
      desk.hand.press(.escape)
      desk.hand.drag(from: desk.hand.onPage(0, 70, 124), to: desk.hand.onPage(0, 70, 500))
      #expect(desk.model.waitingCount == 8, "now it stands somewhere else")
    }
  }

  // MARK: What is written in them

  @Test("Several lines that are pasted in one line keep their words apart")
  func pastingLines() async throws {
    try await Desk.work(.form) { desk in
      desk.hand.click(desk.hand.onPage(0, 150, 161))
      desk.hand.clipboard.clearContents()
      desk.hand.clipboard.setString("12 Foundry Lane\nToronto\n", forType: .string)
      let view = try #require(desk.hand.window.firstResponder as? TypingView)
      #expect(view.readSelection(from: desk.hand.clipboard))
      #expect(self.value("address", desk) == "12 Foundry Lane Toronto")
    }
  }

  @Test("A detail that doesn't fit isn't offered, and what is too long is refused and not cut")
  func tooLong() async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      let engines = Engines.standIns(
        Keeper(WorkInMemory(details: [.postcode: "94107-1234", .city: "Port Ellery"])))
      let hand = Hand(engines: engines)
      defer { hand.close() }
      #expect(hand.open(files.form))
      let page = hand.model.packet.pages[0].id
      let code = BlankPlace(page: page, blank: "postcode")
      let blank = try #require(hand.model.blank(at: code))
      #expect(hand.model.suggestion(for: blank, at: code) == nil)
      let note = try #require(hand.desk.margin.notes.first { $0.id.hasSuffix("postcode") })
      #expect(note.kind == .waiting)

      hand.click(hand.onPage(0, 400, 209))
      hand.type("94107-1")
      #expect(hand.model.message == nil)
      hand.type("2")
      #expect(hand.model.typedText == "94107-1")
      #expect(hand.model.message?.title == "There is no more room here.")
      // It is said for each of them.
      hand.press(.escape)
      hand.model.messages.endShown(nil)
      hand.click(hand.onPage(0, 300, 267))
      hand.type("140520199")
      #expect(hand.model.typedText == "14052019")
      #expect(hand.model.message?.title == "There is no more room here.")
      // The same for a value that VoiceOver puts in, and for letters of an input method.
      let parts = hand.desk.accessibility.elements[0].accessibilityChildren()
      let element = try #require(
        parts?.compactMap { $0 as? NSAccessibilityElement }.first {
          $0.accessibilityLabel() == "Postcode"
        })
      element.setAccessibilityValue("94107-1234")
      #expect(hand.model.answer(in: code)?.answer?.value == "94107-1")
      let view = try #require(hand.window.firstResponder as? TypingView)
      let none = NSRange(location: NSNotFound, length: 0)
      view.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: none)
      view.insertText("é", replacementRange: none)
      #expect(view.string == "14052019" && hand.model.typedText == "14052019")
    }
  }

  @Test("Details that are written down meanwhile are offered at once")
  func newDetails() async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      let engines = Engines.standIns()
      let person = Person(engines.keeper)
      let hand = Hand(Windows(engines: engines, person: person))
      defer { hand.close() }
      #expect(hand.open(files.form))
      #expect(!hand.desk.margin.notes.contains { $0.kind != .waiting })
      person.set([.city: "Port Ellery"])
      hand.settle(0.1)
      #expect(hand.desk.margin.notes.contains { $0.kind == .suggestion("Port Ellery") })
      // Its note goes with Use, and the light that came with the pointer on it goes too.
      let city = BlankPlace(page: hand.model.packet.pages[0].id, blank: "city")
      hand.model.point(to: .blank(city))
      hand.model.useSuggestion(at: city)
      #expect(hand.model.pointedNote == nil)
      hand.press(.escape)
      #expect(hand.desk.margin.head.title == "Seven left to fill")
    }
  }

  @Test("A drag over an answer selects its letters, and Escape during it leaves the blank")
  func draggingOverAnAnswer() async throws {
    try await Desk.work(.form) { desk in
      desk.hand.click(desk.hand.onPage(0, 45, 115))
      desk.hand.type("Nora Ellis")
      desk.hand.press(.escape)
      desk.hand.drag(from: desk.hand.onPage(0, 300, 115), to: desk.hand.onPage(0, 42, 115))
      #expect(desk.model.activeBlank?.blank == "name")
      desk.hand.type("Sam")
      #expect(self.value("name", desk) == "Sam")
      desk.hand.press(.escape)
      desk.hand.mouse(.leftMouseDown, desk.hand.onPage(0, 300, 115))
      for x in stride(from: 290.0, to: 60, by: -20) {
        desk.hand.mouse(.leftMouseDragged, desk.hand.onPage(0, x, 115))
      }
      #expect(desk.model.typing != nil)
      desk.hand.press(.escape)
      desk.hand.mouse(.leftMouseUp, desk.hand.onPage(0, 60, 115))
      desk.hand.settle(0.1)
      #expect(desk.model.typing == nil && self.value("name", desk) == "Sam")
      #expect(desk.model.tool == .fill, "one Escape undoes one thing")
    }
  }

  @Test("A click in a blank that is partly cut by the edge of the window leaves the page alone")
  func clickingNearTheEdge() async throws {
    try await Desk.work(.form) { desk in
      @MainActor func click(_ x: CGFloat, _ y: CGFloat) {
        let before = desk.desk.scrolledTo
        desk.hand.click(desk.hand.onPage(0, x, y))
        desk.hand.wait { !desk.desk.isMoving }
        #expect(desk.model.typing != nil && desk.desk.typedCaret != nil)
        #expect(desk.desk.scrolledTo == before && before.y > 30)
      }
      // Its upper half is out of view. First it is empty, and then it isn't.
      for text in ["Nora Ellis", ""] {
        desk.scroll(0, 116, to: desk.hand.underBar)
        click(100, 122)
        desk.hand.type(text)
        desk.hand.press(.escape)
      }
      #expect(self.value("name", desk) == "Nora Ellis")
      // The same at the foot of the window.
      desk.desk.setZoom(4)
      desk.hand.waitUntilSharp()
      desk.desk.scroll(to: .zero)
      desk.model.write("Olive", in: self.place("animal", desk))
      desk.scroll(0, 262, to: desk.hand.window.frame.height)
      click(60, 257)
      #expect(desk.model.activeBlank?.blank == "animal")
    }
  }

  // MARK: What is said

  @Test("What is full is said again once letters have fitted in between, and not for longer")
  func roomAgain() async throws {
    try await Desk.work(.form) { desk in
      desk.hand.click(desk.hand.onPage(0, 400, 209))
      desk.hand.type("PE47LNX")
      #expect(desk.model.typedText == "PE47LN")
      #expect(desk.model.message?.title == "There is no more room here.")
      desk.hand.press(.delete)
      #expect(desk.model.message == nil)
      desk.hand.type("N")
      #expect(desk.model.message == nil)
      desk.hand.type("X")
      #expect(desk.model.message?.title == "There is no more room here.")
    }
  }

  @Test("Nothing is said of a blank that isn't one, and a click with Fill in makes it one again")
  func countsAgain() async throws {
    try await Desk.work(.form) { desk in
      #expect(desk.model.tool == .fill)
      let phone = desk.hand.onPage(0, 450, 115)
      let menu = try #require(desk.hand.menu(at: phone))
      let index = menu.indexOfItem(withTitle: "Not a Blank")
      try #require(index >= 0)
      menu.performActionForItem(at: index)
      #expect(desk.model.message == nil && desk.model.blank(at: self.place("phone", desk)) == nil)
      desk.hand.click(phone)
      #expect(desk.model.activeBlank?.blank == "phone" && desk.model.message == nil)
    }
  }

  @Test("The head says that a form is ready as soon as the last page was read, blanks or not")
  func readyAfterReading() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.app.person.add(Writing.signature.strokes)
      #expect(first.hand.open(shelf.files.agreement))
      first.hand.desk.reveal(first.model.packet.pages[1].id, nil, isGentle: false)
      first.hand.waitUntilSharp()
      first.hand.type("s")
      first.hand.click(first.hand.onPage(1, 420, 618))
      #expect(first.model.waitingCount == 0 && first.hand.desk.margin.head.title == "Ready to send")
      // A photo has none, and is read as well.
      let photo = try shelf.files.add(try #require(Papers.photo()), named: "Photo.jpg")
      #expect(first.hand.hold([photo], over: CGPoint(x: 600, y: 400), drops: true))
      #expect(first.hand.wait { first.model.packet.pages.count == 4 })
      #expect(first.hand.wait { first.model.blanks.count == 4 })
      first.hand.settle(0.3)
      #expect(first.hand.desk.margin.head.title == "Ready to send")
      #expect(first.quit())

      let second = shelf.sit()
      #expect(second.hand.open(shelf.files.agreement))
      #expect(second.hand.wait { second.model.blanks.count == 4 })
      second.hand.settle(0.3)
      #expect(second.hand.desk.margin.head.title == "Ready to send")
    }
  }

  // MARK: With Text in hand

  @Test("With Text in hand a press on an answer goes into it, and begins nothing on top of it")
  func textOnAnAnswer() async throws {
    try await Desk.work(.form) { desk in
      desk.model.goToBlank(self.place("name", desk))
      desk.hand.type("Nora Ellis")
      desk.hand.press(.escape)
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 70, 117))
      #expect(desk.model.activeBlank?.blank == "name")
      desk.hand.press(.right, flags: .command)
      desk.hand.type("!")
      #expect(self.value("name", desk) == "Nora Ellis!" && desk.marks().count == 1)
      desk.hand.press(.escape)
      desk.take("t")
      desk.hand.drag(from: desk.hand.onPage(0, 70, 117), to: desk.hand.onPage(0, 90, 119))
      #expect(desk.model.activeBlank?.blank == "name" && desk.marks().count == 1)
    }
  }
}
