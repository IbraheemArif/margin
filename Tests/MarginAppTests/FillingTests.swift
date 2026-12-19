import AppKit
import DeskKit
import MarginCore
import MarginUI
import PrivateStore
import Testing

@testable import MarginApp

/// Going through a form with the keyboard, and what is written in its blanks.
extension WindowTests {
  private func place(_ blank: String, _ desk: Desk) -> BlankPlace {
    BlankPlace(page: desk.pages[0].id, blank: blank)
  }

  private func value(_ blank: String, _ desk: Desk) -> String? {
    desk.model.answer(in: place(blank, desk))?.answer?.value
  }

  // MARK: From blank to blank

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
      #expect(desk.desk.margin.head.title == "Ready to send")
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
      desk.model.goToBlank(self.place("cat", desk))
      for isRepeat in [false, true, true, true] {
        desk.hand.key(" ", code: 49, isRepeat: isRepeat)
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
      desk.hand.click(desk.hand.onPage(0, 100, 600))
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
      #expect(desk.marks(1).first?.isSignature == true && desk.model.typing == nil)
    }
  }

  // MARK: Blanks that aren't

  @Test("Delete never takes a blank away. Its menu does, and then it can be had back")
  func notABlank() async throws {
    try await Desk.work(.form) { desk in
      desk.hand.press(.tab)
      desk.hand.type("Sma")
      for _ in 0..<6 { desk.hand.press(.delete) }
      #expect(desk.model.waitingCount == 8 && desk.model.activeBlank?.blank == "name")
      desk.hand.type("Sam")
      #expect(self.value("name", desk) == "Sam" && desk.model.sheet == nil)
      desk.hand.press(.escape)

      @MainActor func choose(_ x: CGFloat, _ y: CGFloat) throws {
        let menu = try #require(desk.menu(at: desk.hand.onPage(0, x, y)))
        let index = menu.indexOfItem(withTitle: "Not a Blank")
        try #require(index >= 0)
        menu.performActionForItem(at: index)
      }
      #expect(
        desk.menu(at: desk.hand.onPage(0, 150, 115))?.item(withTitle: "Not a Blank") == nil,
        "something is written in it")
      try choose(450, 115)
      try choose(100, 207)
      #expect(desk.model.waitingCount == 5)
      // The button is about the last one only.
      desk.hand.settle(0.5)
      #expect(desk.hand.press("Put back"))
      #expect(desk.model.waitingCount == 6)
      #expect(desk.model.blank(at: self.place("city", desk)) != nil)
      #expect(desk.model.blank(at: self.place("phone", desk)) == nil)
      // And later a click with Fill has the same effect.
      desk.hand.click(desk.hand.onPage(0, 450, 115))
      #expect(desk.model.activeBlank?.blank == "phone" && desk.model.waitingCount == 7)

      // The text view that lies over an empty blank offers it as well.
      #expect(desk.hand.window.firstResponder is TypingView)
      let menu = desk.menu(at: desk.hand.onPage(0, 450, 115))
      #expect(menu?.items.first?.title == "Not a Blank" && menu?.item(withTitle: "Paste") != nil)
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
      // It is said once, and a problem isn't pushed away by it.
      hand.model.say("Something went wrong.", kind: .problem)
      hand.press(.escape)
      hand.click(hand.onPage(0, 300, 267))
      hand.type("140520199")
      #expect(hand.model.typedText == "14052019")
      #expect(hand.model.message?.title == "Something went wrong.")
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
        desk.scroll(0, 116, to: Measure.bar)
        click(100, 122)
        desk.hand.type(text)
        desk.hand.press(.escape)
      }
      #expect(self.value("name", desk) == "Nora Ellis")
      // The same at the foot, beside the tray.
      desk.desk.setZoom(4)
      desk.hand.waitUntilSharp()
      desk.desk.scroll(to: .zero)
      desk.model.write("Olive", in: self.place("animal", desk))
      desk.scroll(0, 262, to: desk.hand.window.frame.height)
      click(60, 257)
      #expect(desk.model.activeBlank?.blank == "animal")
    }
  }

  @Test("Command-Delete and Command with the arrows mean the text and not the pages")
  func textKeys() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      desk.hand.type("first line")
      desk.hand.press(.enter)
      desk.hand.type("second")
      let view = try #require(desk.hand.window.firstResponder as? TypingView)
      desk.hand.press(.up, flags: .command)
      #expect(view.selectedRange().location == 0)
      desk.hand.press(.down, flags: .command)
      #expect(view.selectedRange().location == 17)
      desk.hand.press(.delete, flags: .command)
      #expect(desk.model.typedText == "first line\n")
      #expect(desk.pages.count == 3 && desk.model.currentPage == desk.pages[0].id)
      desk.hand.press(.escape)

      desk.hand.command("f")
      desk.hand.settle(0.4)
      desk.hand.type("rent")
      desk.hand.press(.delete, flags: .command)
      desk.hand.settle(0.1)
      #expect(desk.model.find.text.isEmpty && desk.pages.count == 3)
      desk.hand.press(.escape)
      desk.hand.settle(0.1)
      #expect(!desk.model.find.isOpen && desk.hand.window.firstResponder === desk.desk.view)
      // On the paper the same key is about the page.
      desk.hand.press(.delete, flags: .command)
      #expect(desk.pages.count == 2)
    }
  }

  // MARK: The head of the margin

  @Test("Only a form is ready to send. Otherwise the margin says which page this is")
  func headOfTheMargin() async throws {
    try await Desk.work(.statement) { desk in
      desk.hand.settle(0.3)
      #expect(desk.desk.margin.head.title == "One page")
    }
    try await Desk.work(.nothing) { desk in
      let file = try desk.files.add(Papers.report(4), named: "Report.pdf")
      #expect(desk.hand.open(file))
      desk.hand.settle(0.3)
      #expect(desk.desk.margin.head.title == "Page 1 of 4")
      desk.hand.scroll(900)
      desk.hand.settle(0.4)
      #expect(desk.desk.margin.head.title == "Page 2 of 4")
      desk.hand.press(.down, flags: .command)
      #expect(desk.desk.margin.head.title == "Page 3 of 4")
    }
  }
}
