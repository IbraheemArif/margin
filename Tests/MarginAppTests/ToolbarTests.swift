import AppKit
import DeskKit
import MarginCore
import Testing

@testable import MarginApp
@testable import MarginUI

/// The toolbar in a real window: what each tool takes in hand, and what a click and a drag do with it then.
extension WindowTests {
  // MARK: Where it is

  @Test(
    "All tools are seen with their names at every size, and nothing lies over the paper",
    arguments: [CGSize(width: 900, height: 600), CGSize(width: 1440, height: 900), CGSize(width: 2505, height: 1303)])
  func toolsAtEverySize(size: CGSize) async throws {
    try await Desk.work(.form, size: size) { desk in
      let hand = desk.hand
      hand.settle(0.3)
      var last: CGRect?
      let measure = ToolbarMeasure(window: size)
      for place in measure.groups.joined() {
        let frame = try #require(place.frame(in: hand), "\(place)")
        #expect(frame.minX >= 0 && frame.maxX <= size.width && frame.maxY < hand.underBar, "\(place): \(frame)")
        if let last { #expect(frame.minX >= last.maxX && frame.minY == last.minY, "\(place) lies on another one") }
        last = frame
      }
      for name in ["Pages", "Undo", "Redo", "View", "Find", "Margin", "Print", "Save…", "Send a copy"] {
        let frame = try #require(hand.frame(of: name), "\(name)")
        // With the room for the ring of the keys.
        #expect(
          frame.minX >= Measure.barLeading - 5 && frame.maxX <= size.width && frame.maxY <= 57, "\(name): \(frame)")
      }
      // Whatever is in hand, the paper stays where it is.
      let paper = hand.onPage(0, 0, 0)
      for tool in ToolbarTool.allCases {
        desk.model.pickUp(tool, opensPad: false)
        hand.settle(0.05)
        #expect(hand.onPage(0, 0, 0) == paper, "\(tool)")
      }
      desk.model.endHiding()
      desk.model.beginCropping()
      hand.settle(0.1)
      #expect(hand.onPage(0, 0, 0) == paper && hand.frame(of: "Cancel") != nil)
    }
  }

  @Test("Without a document there is only the title bar, and the paper begins under both")
  func toolbarComesWithTheDocument() async throws {
    try await Desk.work(.nothing, size: Measure.openingWindow) { desk in
      #expect(desk.hand.frame(of: "Draw") == nil && desk.hand.frame(of: "Undo") == nil)
      try #require(desk.hand.open(desk.files.agreement))
      #expect(desk.hand.frame(of: "Draw") != nil)
      let measure = ToolbarMeasure(window: Measure.openingWindow)
      #expect(desk.hand.underBar == Measure.bar + measure.height)
      desk.hand.window.setContentSize(CGSize(width: 2505, height: 1303))
      desk.hand.settle(0.3)
      #expect(desk.hand.underBar == Measure.bar + ToolbarMeasure(window: CGSize(width: 2505, height: 1303)).height)
      // As a file that is put away leaves the window.
      desk.hand.controller.putAway()
      desk.hand.settle(0.2)
      #expect(desk.hand.frame(of: "Draw") == nil)
    }
  }

  // MARK: What is in hand

  @Test("Every button takes its tool in hand, one is lit at a time, and a second press puts it down")
  func pressingTools() async throws {
    try await Desk.work(.agreement, hasSignature: true) { desk in
      let (hand, model) = (desk.hand, desk.model)
      #expect(model.litTool == .select)
      // It has a button of its own that is called Sign.
      model.switchMargin()
      hand.settle(0.3)
      for tool in ToolbarTool.allCases where tool != .select && tool != .findPrivate {
        #expect(hand.press(tool.name), "\(tool)")
        #expect(model.litTool == tool, "\(tool)")
        hand.settle(NSEvent.doubleClickInterval)
        #expect(hand.press(tool.name))
        #expect(model.litTool == .select && model.tool == nil && model.carried == nil, "\(tool)")
        hand.settle(NSEvent.doubleClickInterval)
      }
      #expect(hand.press("Draw") && hand.press("Select") && model.litTool == .select)
      #expect(hand.press("Stamp"))
      hand.press(.escape)
      #expect(model.litTool == .select && model.carried == nil)
    }
  }

  @Test("White out begins with areas and Black out with words, and each remembers what was chosen for it")
  func twoWaysToCover() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      desk.take("b")
      #expect(model.litTool == .blackOut && model.options.blackOut == .words)
      hand.drag(from: hand.onPage(0, 182, 526), to: hand.onPage(0, 232, 526))
      #expect(desk.marks().last?.blackout?.text?.contains("Nora Ellis") == true)
      desk.take("w")
      #expect(model.litTool == .whiteOut && model.options.blackOut == .area)
      let before = desk.marks().count
      hand.drag(from: hand.onPage(0, 300, 120), to: hand.onPage(0, 380, 160))
      #expect(desk.marks().count == before + 1 && desk.marks().last?.isWhiteOut == true)
      #expect(desk.marks().last?.frame.isNear(CGRect(x: 300, y: 632, width: 80, height: 40), within: 3) == true)
      #expect(hand.press("Words") && model.options.blackOut == .words)
      desk.take("b")
      #expect(model.options.blackOut == .words && hand.press("Area"))
      desk.take("w")
      #expect(model.options.blackOut == .words)
      desk.take("b")
      #expect(model.options.blackOut == .area)
    }
  }

  @Test("Shapes takes the shape that was used last, and draws it")
  func lastShape() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      #expect(hand.press("Shapes") && model.options.draw.shape == .box)
      #expect(hand.press("Star"))
      hand.drag(from: hand.onPage(0, 300, 120), to: hand.onPage(0, 380, 190))
      #expect(desk.marks().last?.shape == .star)
      desk.take("d")
      #expect(model.options.draw.shape == .pen && model.litTool == .draw)
      hand.settle(NSEvent.doubleClickInterval)
      #expect(hand.press("Shapes") && model.options.draw.shape == .star)
    }
  }

  @Test("Today’s date fills a blank or stands on the page, and the tool from before comes back")
  func datePutDown() async throws {
    try await Desk.work(.form) { desk in
      let (hand, model) = (desk.hand, desk.model)
      #expect(model.litTool == .fill)
      #expect(hand.press("Date") && model.litTool == .date && model.message == nil)
      let name = try #require(model.allBlanks.first { $0.blank.kind == .line })
      hand.click(hand.onPage(0, name.blank.area.midX, desk.pages[0].size.height - name.blank.area.midY))
      #expect(model.answer(in: name.place)?.answer?.value == TodaysDate.spoken())
      #expect(model.litTool == .fill && model.carried == nil)

      desk.take("d")
      hand.settle(NSEvent.doubleClickInterval)
      #expect(hand.press("Date") && model.tool == nil)
      hand.click(hand.onPage(0, 300, 580))
      #expect(desk.marks().last?.note?.text == TodaysDate.spoken())
      #expect(model.litTool == .draw, "the pen is in hand again")
    }
  }

  @Test("Stamp has all of them in its options and takes the last one the next time")
  func stampPutDown() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      #expect(hand.press("Stamp") && model.carried == "stamp PAID" && model.message == nil)
      for word in Words.current.shelf.stampWords { #expect(hand.frame(of: word) != nil, "\(word)") }
      #expect(hand.press("DRAFT") && model.carried == "stamp DRAFT" && model.litTool == .stamp)
      hand.click(hand.onPage(0, 300, 300))
      guard case .stamp(let stamp)? = desk.marks().last?.kind else {
        Issue.record("there is no stamp")
        return
      }
      #expect(stamp.text == "DRAFT" && model.litTool == .select)
      hand.settle(NSEvent.doubleClickInterval)
      #expect(hand.press("Stamp") && model.carried == "stamp DRAFT")
    }
  }

  @Test("Yours opens and closes the column, and what is in hand stays in hand")
  func yoursInTheToolbar() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      desk.take("d")
      let place = try #require(ToolbarPlace.yours.frame(in: hand))
      for isOpen in [true, false] {
        hand.click(CGPoint(x: place.midX, y: place.midY))
        #expect(model.yoursIsOpen == isOpen && model.litTool == .draw)
        hand.settle(NSEvent.doubleClickInterval)
      }
      #expect(hand.choose("Show Yours") && model.yoursIsOpen)
    }
  }

  /// What the list at the end of the toolbar would show.
  @MainActor private func further(_ desk: Desk) throws -> [(title: String, isOn: Bool, action: () -> Void)] {
    var items: [MenuAnchor.Item] = []
    MenuAnchor.onShow = { items = $0 }
    defer { MenuAnchor.onShow = nil }
    desk.hand.settle(NSEvent.doubleClickInterval)
    #expect(desk.hand.press("More tools"))
    return items.map {
      if case .choice(let title, let isOn, let action) = $0 { (title, isOn, action) } else { ("", false, {}) }
    }
  }

  @Test("Page numbers and the watermark are in the toolbar, with their options in the margin")
  func labelsFromTheToolbar() async throws {
    try await Desk.report(3, size: Measure.openingWindow) { desk in
      let (hand, model) = (desk.hand, desk.model)
      desk.take("d")
      #expect(hand.press("Numbers") && model.labels?.kind == .numbers && model.litPlace == .numbers)
      #expect(model.marginIsOpen && hand.frame(of: "Number") != nil)
      #expect(hand.press("Add to 3 pages"))
      #expect(desk.pages.allSatisfy { $0.number != nil && $0.marks.isEmpty } && model.labels == nil)
      #expect(model.litPlace == .tool(.select))
      hand.settle(NSEvent.doubleClickInterval)
      #expect(hand.press("Watermark") && model.labels?.words == "DRAFT" && model.litPlace == .watermark)
      model.labels?.pages = .range
      model.labels?.to = 1
      hand.settle(0.2)
      #expect(hand.press("Add to 1 page") && desk.pages.map { $0.watermark != nil } == [true, false, false])
      // A second press takes it back, and so does any tool.
      hand.settle(NSEvent.doubleClickInterval)
      #expect(hand.press("Numbers") && model.labels != nil)
      hand.settle(NSEvent.doubleClickInterval)
      #expect(hand.press("Numbers") && model.labels == nil)
      hand.settle(NSEvent.doubleClickInterval)
      #expect(hand.press("Watermark") && hand.press("Select") && model.labels == nil)
    }
  }

  @Test("In a narrow window those at the end are in a list, which is lit while one of them is in use")
  func listAtTheEnd() async throws {
    try await Desk.report(3, size: Measure.smallestWindow) { desk in
      let (hand, model) = (desk.hand, desk.model)
      #expect(hand.frame(of: "Watermark") == nil && hand.frame(of: "Find private") != nil)
      var items = try self.further(desk)
      #expect(items.map(\.title).last == "Watermark…" && !items.contains { $0.isOn })
      let bar = Set(hand.menuItems.map(\.title))
      #expect(items.allSatisfy { bar.contains($0.title) })
      items.last?.action()
      #expect(model.labels?.kind == .watermark)
      hand.settle(0.2)
      items = try self.further(desk)
      #expect(items.last?.isOn == true)
      let room = try #require(hand.frame(of: "More tools"))
      #expect(hand.press("Cancel") && model.labels == nil)
      hand.settle(0.2)
      #expect(hand.frame(of: "More tools") == room, "it is as wide with the name of the tool on it")
      hand.window.setContentSize(Measure.openingWindow)
      hand.settle(0.3)
      #expect(hand.frame(of: "More tools") == nil && hand.frame(of: "Watermark") != nil)
    }
  }

  @Test("Find private is lit while it looks and asks, and another tool ends it")
  func findPrivateIsLit() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      desk.take("d")
      #expect(hand.press("Find private") && model.litTool == .findPrivate)
      #expect(hand.wait(20) { model.hiding?.progress == nil })
      #expect(model.hiding != nil && model.litTool == .findPrivate && hand.frame(of: "Cancel") != nil)
      hand.settle(NSEvent.doubleClickInterval)
      #expect(hand.press("Find private") && model.hiding == nil && model.litTool == .draw)
      hand.settle(NSEvent.doubleClickInterval)
      #expect(hand.press("Find private") && hand.press("Highlight"))
      #expect(model.hiding == nil && model.litTool == .highlight)
    }
  }

  // MARK: Note

  @Test("Note highlights the words under a drag and writes beside them, and a click begins one at that height")
  func noteTool() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      desk.readWords()
      model.switchMargin()
      #expect(!model.marginIsOpen)
      desk.take("n")
      #expect(model.litTool == .note && model.marginIsOpen, "what is written stands there")
      hand.drag(from: hand.onPage(0, 182, 526), to: hand.onPage(0, 232, 526))
      let highlight = try #require(desk.marks().first)
      #expect(highlight.highlight != nil && highlight.ink == .yellow && model.remark?.mark.id == highlight.id)
      hand.settle(0.3)
      hand.type("Ask")
      #expect(model.remark?.draft == "Ask")
      // A click on the paper ends it and begins no other one.
      hand.click(hand.onPage(0, 300, 120))
      #expect(model.remark == nil && desk.marks().count == 1 && desk.marks()[0].remark == "Ask")
      #expect(model.litTool == .note)

      hand.settle(NSEvent.doubleClickInterval)
      hand.click(hand.onPage(0, 300, 120))
      let begun = try #require(model.remark)
      #expect(begun.isNew && abs(begun.mark.frame.midY - (desk.pages[0].size.height - 120)) < 1)
      hand.settle(0.3)
      hand.type("Here")
      hand.press(.escape)
      #expect(desk.marks().count == 2 && desk.marks()[1].remark == "Here")
      // On a highlight it goes on with what is written there.
      hand.settle(NSEvent.doubleClickInterval)
      hand.click(hand.onPage(0, 205, 526))
      #expect(model.remark?.mark.id == highlight.id && model.remark?.draft == "Ask")
    }
  }

  @Test("On words that are selected Note works at once, with its button as with its letter")
  func noteOnSelectedWords() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      desk.readWords()
      hand.click(hand.onPage(0, 205, 526), clicks: 2)
      #expect(model.hasSelectedWords && hand.press("Note"))
      #expect(model.remark != nil && desk.marks().count == 1 && model.litTool == .select)
      hand.press(.escape)
      hand.click(hand.onPage(0, 400, 526), clicks: 2)
      hand.type("n")
      #expect(model.remark != nil && desk.marks().count == 2)
    }
  }

  // MARK: Edit text

  @Test("Edit text frames the line under the pointer, a click makes it editable, and the tool stays for the next one")
  func editTextTool() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      desk.readWords()
      desk.take("e")
      #expect(model.litTool == .editText)
      let place = hand.onPage(0, 205, 526)
      #expect(desk.pointer(at: place) == .iBeam)
      let frame = try #require(desk.desk.overlay.editableLine)
      let sheet = try #require(desk.desk.sheet(of: desk.pages[0].id))
      #expect(frame.contains(sheet.onDesk(CGPoint(x: 205, y: desk.pages[0].size.height - 526))) && frame.height < 30)
      #expect(desk.pointer(at: hand.onPage(0, 300, 20)) == .arrow && desk.desk.overlay.editableLine == nil)
      hand.click(hand.onPage(0, 300, 20))
      #expect(model.typing == nil && model.message == nil && desk.marks().isEmpty, "nothing is printed there")

      hand.click(place)
      let line = model.typedText
      #expect(model.typing != nil && line.contains("Nora") && model.litTool == .editText)
      #expect(desk.marks().count == 2 && desk.marks()[0].isWhiteOut)
      hand.type("X")
      #expect(
        model.typedText.count == line.count + 1 && model.typedText.contains("X"), "the caret is where one clicked")
      // The next line, straight away.
      hand.click(hand.onPage(0, 205, 539))
      #expect(model.typing != nil && model.typedText != line && !model.typedText.contains("X"))
      #expect(desk.marks().count == 4 && model.litTool == .editText)
      // Whoever changes nothing has done nothing.
      hand.press(.escape)
      #expect(desk.marks().count == 2 && model.typing == nil && model.litTool == .editText)
      hand.press(.escape)
      #expect(model.litTool == .select)
    }
  }

  @Test("Where a line can't be changed a click says why, and no frame promises it")
  func linesThatCantBeEdited() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      desk.readWords()
      let text = try #require(model.texts.text(on: desk.pages[0]))
      let word = try #require(text.word(at: CGPoint(x: 205, y: desk.pages[0].size.height - 526), within: 2, except: []))
      let area = try #require(text.areas(of: word, except: []).first)
      model.add(.blackout(area, text: "x"), to: desk.pages[0].id)
      model.select(nil)
      desk.take("e")
      for place in [hand.onPage(0, 205, 526), hand.onPage(0, 100, 526)] {
        #expect(desk.pointer(at: place) == .arrow && desk.desk.overlay.editableLine == nil)
        hand.click(place)
        #expect(model.message?.title == "Something on this line is blacked out or whited out." && model.typing == nil)
        model.messages.endShown(nil)
      }
      #expect(desk.marks().count == 1)
    }
  }

  @Test("On a scan Edit text covers the line and lets the same words be typed on")
  func scansCanBeEdited() async throws {
    try await Desk.work(.nothing) { desk in
      let lines = ["The rent is 900 dollars", "Pets are not allowed here"]
      try #require(desk.hand.open(desk.files.add(Scans.file([lines]), named: "Scan.pdf")))
      let (hand, model) = (desk.hand, desk.model)
      let page = desk.pages[0]
      #expect(hand.wait(20) { model.texts.text(on: page)?.isEmpty == false })
      let word = try #require(model.texts.words(on: page).first { $0.text == "rent" }).area
      let place = hand.onPage(0, word.midX, page.size.height - word.midY)
      desk.take("e")
      #expect(desk.pointer(at: place) == .iBeam && desk.desk.overlay.editableLine != nil)
      hand.click(place)
      #expect(model.typing != nil && model.litTool == .editText)
      #expect(desk.marks().contains { $0.note?.text == lines[0] } && desk.marks().contains { $0.cover?.paper != nil })
      // Whoever changes nothing has done nothing.
      hand.press(.escape)
      #expect(desk.marks().isEmpty)
    }
  }

  @Test("Words that are selected are editable as soon as Edit text is picked up")
  func editSelectedWords() async throws {
    try await Desk.work(.agreement) { desk in
      desk.readWords()
      desk.hand.click(desk.hand.onPage(0, 205, 526), clicks: 2)
      desk.take("e")
      #expect(desk.model.typedText.contains("Nora Ellis") && desk.model.litTool == .editText)
      desk.hand.press(.escape)
      #expect(desk.marks().isEmpty && desk.model.litTool == .editText)
    }
  }

  // MARK: The title bar

  @Test("Undo and Redo in the bar are the menu's: dimmed, named, and about what is being typed")
  func stepsInTheBar() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model, state) = (desk.hand, desk.model, desk.hand.controller.state)
      #expect(!state.undo.isEnabled && !state.redo.isEnabled)
      let mark = Mark.box(CGRect(x: 200, y: 300, width: 90, height: 60))
      model.add(mark, to: desk.pages[0].id)
      #expect(hand.wait { state.undo.isEnabled })
      #expect(state.undo.title == "Undo \(model.packet.undoName ?? "?")")
      #expect(hand.press("Undo") && desk.marks().isEmpty)
      #expect(hand.wait { !state.undo.isEnabled && state.redo.isEnabled })
      #expect(hand.press("Redo") && desk.marks().count == 1)
      // In a field it is about the letters there.
      #expect(hand.press("Find"))
      hand.settle(0.4)
      hand.type("rent")
      #expect(state.undo == BarStep("Undo", isEnabled: true))
      #expect(hand.press("Undo"))
      #expect(model.find.text.isEmpty && desk.marks().count == 1)
    }
  }

  @Test("Save and Print in the bar take the last look, as their items in the menu do")
  func savingFromTheBar() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      for (name, aim) in [("Save…", LastLook.Aim.save), ("Send a copy", .send)] {
        #expect(hand.press(name))
        #expect(model.aim == aim && model.sheet != nil, "\(name)")
        hand.press(.escape)
        hand.settle(0.4)
      }
      #expect(hand.press("Print"))
      #expect(hand.wait(20) { hand.printed.count == 1 })
    }
  }

  @Test("The pages and the margin are opened and closed from the bar and from the View menu")
  func sidesFromTheBar() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      #expect(model.pagesAreOpen && hand.press("Pages") && !model.pagesAreOpen)
      hand.command("p", .option)
      #expect(model.pagesAreOpen && hand.choose("Hide Pages") && !model.pagesAreOpen)
      hand.command("p", .control)
      #expect(model.pagesAreOpen, "whoever goes to them has to see them")
      #expect(model.marginIsOpen && hand.press("Margin") && !model.marginIsOpen)
      hand.command("m", .option)
      #expect(model.marginIsOpen && hand.choose("Hide Margin") && !model.marginIsOpen)
    }
  }

  @Test("All that can be pressed in the toolbar is in the menu of tools, with its letter beside it")
  func toolsInTheMenu() async throws {
    try await Desk.work(.agreement) { desk in
      let tools = desk.hand.menuItems.filter { $0.action == #selector(DocumentWindowController.chooseTool(_:)) }
      #expect(tools.count == 14 && tools.map(\.tag) == Array(0..<14))
      for (item, tool) in zip(tools, ToolbarTool.allCases) {
        #expect(item.badge?.stringValue == tool.key.map { String($0).uppercased() }, "\(tool)")
        // A letter alone would be taken away from typing.
        #expect(item.keyEquivalent.isEmpty || item.keyEquivalentModifierMask.contains(.command), "\(tool)")
      }
      desk.model.pickUp(.whiteOut)
      #expect(tools.filter { desk.hand.isEnabled($0) && $0.state == .on }.map(\.tag) == [11])
      #expect(desk.hand.choose("CONFIDENTIAL") && desk.model.carried == "stamp CONFIDENTIAL")
    }
  }
}

extension ToolbarPlace {
  @MainActor fileprivate func frame(in hand: Hand) -> CGRect? { hand.frame(of: name) }
}
