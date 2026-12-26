import AppKit
import DeskKit
import MarginCore
import MarginUI
import PDFKit
import Testing

@testable import MarginApp

extension WindowTests {
  // MARK: With the pointer

  @Test("Dragging over words selects them by letters, from line to line, and copies them as text")
  func selectingWords() async throws {
    try await Desk.work(.agreement) { desk in
      desk.hand.wait { !desk.desk.wordsAreMissing }
      // From the middle of *Nora* to the end of *after* in the line below.
      desk.hand.drag(from: desk.hand.onPage(0, 192, 526), to: desk.hand.onPage(0, 130, 539))
      let selected = try #require(desk.model.selectedText)
      #expect(selected == "ra Ellis, who will live there and look after", "\(selected)")
      #expect(desk.marks().isEmpty && !desk.model.packet.canUndo)
      desk.hand.command("c")
      #expect(desk.hand.clipboard.string(forType: .string) == selected)
      #expect(desk.hand.choose("Copy"))
      // A click lets go.
      desk.hand.click(desk.hand.onPage(0, 300, 250))
      #expect(desk.model.wordSelection == nil)
      #expect(!desk.hand.choose("Copy"), "there is nothing to copy")
    }
  }

  @Test("A double click selects the word, a triple click the line, and Shift goes on from there")
  func selectingByWordAndLine() async throws {
    try await Desk.work(.agreement) { desk in
      desk.hand.wait { !desk.desk.wordsAreMissing }
      desk.hand.click(desk.hand.onPage(0, 205, 526), clicks: 2)
      #expect(desk.model.selectedText == "Ellis", "without its comma")
      desk.hand.click(desk.hand.onPage(0, 236, 526), flags: .shift)
      #expect(desk.model.selectedText?.hasPrefix("Ellis, w") == true)
      desk.hand.click(desk.hand.onPage(0, 205, 526), clicks: 3)
      #expect(
        desk.model.selectedText == "Edith Whitlock lets the home to Nora Ellis, who will live")
      // Back over where it began.
      desk.hand.click(desk.hand.onPage(0, 205, 526), clicks: 2)
      desk.hand.click(desk.hand.onPage(0, 183, 526), flags: .shift)
      #expect(desk.model.selectedText?.hasSuffix("Nora Ellis") == true)
      #expect(desk.model.tool == nil)
    }
  }

  @Test("The keyboard selects the page, changes what is selected, and lets go")
  func selectingWithKeys() async throws {
    try await Desk.work(.agreement) { desk in
      desk.hand.wait { !desk.desk.wordsAreMissing }
      desk.hand.command("a")
      #expect(desk.hand.wait { desk.model.hasSelectedWords })
      let all = try #require(desk.model.selectedText)
      #expect(all.contains("Rental agreement") && all.contains("5550104728"))
      #expect(!all.contains("What we agreed"), "only the page in view")
      desk.hand.press(.left, flags: .shift)
      #expect(desk.model.selectedText?.count == all.count - 1)
      desk.hand.press(.escape)
      #expect(!desk.model.hasSelectedWords)
      desk.hand.click(desk.hand.onPage(0, 205, 526), clicks: 2)
      desk.hand.press(.left, flags: .shift)
      #expect(desk.model.selectedText == "Elli")
      desk.hand.press(.right, flags: [.shift, .option])
      desk.hand.press(.right, flags: [.shift, .option])
      #expect(desk.model.selectedText == "Ellis, who")
      desk.hand.press(.down, flags: .shift)
      #expect(desk.model.selectedText?.hasPrefix("Ellis, who will live there and look") == true)
    }
  }

  @Test("What was found stays selected, so the keyboard can begin anywhere")
  func selectingWhatWasFound() async throws {
    try await Desk.work(.agreement) { desk in
      desk.hand.command("f")
      desk.hand.settle(0.4)
      desk.hand.type("heating")
      #expect(desk.hand.wait { desk.model.foundPlaces.count == 1 })
      desk.hand.press(.escape)
      #expect(desk.hand.wait { desk.model.selectedText == "heating" })
      desk.hand.settle(0.2)
      desk.hand.press(.right, flags: [.shift, .option])
      #expect(desk.model.selectedText == "heating are")
      desk.hand.command("h", .shift)
      #expect(desk.marks().count == 1)
    }
  }

  @Test("A selection goes on over the next page")
  func selectingOverPages() async throws {
    try await Desk.work(.agreement) { desk in
      desk.hand.scroll(560)
      desk.hand.waitUntilSharp()
      desk.hand.wait { !desk.desk.wordsAreMissing }
      desk.hand.drag(from: desk.hand.onPage(0, 70, 675), to: desk.hand.onPage(1, 190, 130))
      let text = try #require(desk.model.selectedText)
      #expect(text.hasPrefix("Passport 5550104728") && text.contains("What we"))
      #expect(desk.model.selectedLetters.map(\.page.id) == Array(desk.pages.prefix(2).map(\.id)))
    }
  }

  @Test("Words are known on every page one scrolls to, and only the last ones are remembered")
  func wordsFurtherDown() async throws {
    try await Desk.work(.nothing) { desk in
      let file = try desk.files.add(Papers.report(60), named: "Report.pdf")
      #expect(desk.hand.open(file))
      desk.model.choose(.blackOut)
      for number in stride(from: 5, through: 59, by: 6) {
        desk.desk.reveal(desk.pages[number].id, nil, isGentle: false)
        #expect(desk.hand.wait { !desk.desk.wordsAreMissing })
      }
      desk.hand.waitUntilSharp()
      desk.hand.drag(from: desk.hand.onPage(59, 90, 135), to: desk.hand.onPage(59, 200, 135))
      #expect(desk.marks(59).first?.blackout?.text?.isEmpty == false)
      desk.model.choose(nil)
      desk.hand.drag(from: desk.hand.onPage(59, 90, 180), to: desk.hand.onPage(59, 200, 180))
      #expect((desk.model.selectedText ?? "").count > 10)
      // What nobody looked at for long is read again when it is needed.
      var text: String?
      desk.model.select(
        words: WordSelection(
          page: desk.pages[0].id, anchor: 0..<0, head: WordPlace(page: desk.pages[50].id, index: 4))
      )
      desk.model.withSelectedText { text = $0 }
      #expect(desk.hand.wait(20) { text != nil })
      #expect(text?.hasPrefix("Part 1\n") == true && text?.contains("Part 50\n") == true)
      #expect(text?.hasSuffix("\nPart") == true)
    }
  }

  @Test("Words under a black area are never selected, shown or copied")
  func selectingUnderBlack() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 182, 526), to: desk.hand.onPage(0, 212, 526))
      desk.hand.press(.escape)
      desk.hand.click(desk.hand.onPage(0, 100, 526), clicks: 3)
      #expect(desk.model.selectedText == "Edith Whitlock lets the home to who will live")
      desk.hand.command("a")
      desk.hand.settle(0.2)
      #expect(desk.model.selectedText?.contains("Nora") == false)
      // Covered while it is selected, it is gone from the selection as well.
      desk.hand.click(desk.hand.onPage(0, 110, 675), clicks: 3)
      #expect(desk.model.selectedText?.contains("5550104728") == true)
      desk.model.add(
        .blackout(CGRect(x: 66, y: 104, width: 140, height: 26)), to: desk.pages[0].id)
      #expect(desk.model.selectedText?.contains("5550104728") == false)
    }
  }

  @Test("A mark under the pointer is picked as before, and no words are")
  func marksBeforeWords() async throws {
    try await Desk.work(.agreement) { desk in
      desk.hand.wait { !desk.desk.wordsAreMissing }
      desk.model.add(
        Mark(.highlighter(Stroke([CGPoint(x: 60, y: 792 - 526), CGPoint(x: 280, y: 792 - 526)]))),
        to: desk.pages[0].id)
      let before = try #require(desk.marks().first).frame
      desk.hand.drag(from: desk.hand.onPage(0, 100, 526), to: desk.hand.onPage(0, 130, 566))
      #expect(desk.model.wordSelection == nil)
      #expect(desk.marks()[0].frame.isNear(before.offsetBy(dx: 30, dy: -40)))
    }
  }

  @Test("The pointer says what it would do")
  func pointer() async throws {
    try await Desk.work(.agreement) { desk in
      desk.hand.wait { !desk.desk.wordsAreMissing }
      @MainActor func cursor(_ x: CGFloat, _ y: CGFloat, _ flags: NSEvent.ModifierFlags = [])
        -> NSCursor
      {
        desk.pointer(at: desk.hand.onPage(0, x, y), flags: flags)
      }
      #expect(cursor(200, 526) == .iBeam)
      #expect(cursor(300, 250) == .arrow)
      desk.model.choose(.draw)
      #expect(cursor(200, 526) == .crosshair)
      var options = desk.model.options
      options.draw.shape = .highlighter
      desk.model.setOptions(options)
      #expect(cursor(200, 526) == .iBeam)
      #expect(cursor(200, 526, .option) == .crosshair)
      #expect(cursor(300, 250) == .crosshair)
      #expect(cursor(44, 526) == .iBeam, "beside a line it begins with the line")
    }
  }

  @Test("Over the toolbar, the margin and a sheet the pointer is an arrow, and the tool's again after")
  func pointerElsewhere() async throws {
    try await Desk.work(.agreement) { desk in
      // Only a corner of the window is on the screen, or it would hear of the real pointer as well.
      let onScreen = try #require(NSScreen.main).frame.intersection(desk.hand.window.frame)
      #expect(onScreen.width <= 1 && onScreen.height <= 1)
      desk.take("d")
      let paper = desk.hand.onPage(0, 300, 250)
      let draw = try #require(desk.hand.frame(of: "Draw"))
      let tool = CGPoint(x: draw.midX, y: draw.midY)
      #expect(desk.pointer(at: paper) == .crosshair)
      #expect(desk.pointer(at: tool) == .arrow)
      // Whatever lies there may show a pointer of its own, and nothing takes it away again.
      desk.desk.show(.iBeam)
      #expect(desk.pointer(at: tool + CGPoint(x: 4, y: 0)) == .iBeam)
      #expect(desk.pointer(at: paper) == .crosshair)
      #expect(desk.pointer(at: CGPoint(x: 1100, y: 400)) == .arrow)
      #expect(desk.pointer(at: desk.hand.onPage(0, -40, 250)) == .arrow, "beside the paper")
      _ = desk.pointer(at: paper)
      desk.hand.press(.escape)
      #expect(desk.desk.pointer == .arrow, "also if it doesn't move")
      desk.take("d")
      #expect(desk.desk.pointer == .crosshair)
      desk.hand.command("g", .option)
      desk.hand.settle(0.4)
      #expect(desk.desk.pointer == .arrow, "the page is under a sheet")
      #expect(desk.pointer(at: paper) == .arrow)
    }
  }

  // MARK: What the Mac offers

  @Test("Services get the words that are selected, and nothing else")
  func services() async throws {
    try await Desk.work(.agreement) { desk in
      desk.hand.wait { !desk.desk.wordsAreMissing }
      let view = desk.desk.view
      #expect(view.validRequestor(forSendType: .string, returnType: nil) == nil)
      desk.hand.click(desk.hand.onPage(0, 205, 526), clicks: 2)
      #expect(view.validRequestor(forSendType: .string, returnType: nil) as? NSView === view)
      #expect(
        view.validRequestor(forSendType: .string, returnType: .string) == nil,
        "it can't change them")
      let board = NSPasteboard.withUniqueName()
      defer { board.releaseGlobally() }
      #expect(view.writeSelection(to: board, types: [.string]))
      #expect(board.string(forType: .string) == "Ellis")
    }
  }

  @Test("The menu under the pointer begins with the word it was opened on")
  func wordMenu() async throws {
    try await Desk.work(.agreement) { desk in
      desk.hand.wait { !desk.desk.wordsAreMissing }
      let place = desk.hand.onPage(0, 205, 526)
      let event = try #require(
        NSEvent.mouseEvent(
          with: .rightMouseDown,
          location: CGPoint(x: place.x, y: desk.hand.window.frame.height - place.y),
          modifierFlags: [], timestamp: 0, windowNumber: desk.hand.window.windowNumber,
          context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
      let menu = try #require(desk.desk.menu(for: event))
      #expect(menu.items.prefix(4).map(\.title) == ["Look Up “Ellis”", "", "Copy", "Highlight"])
      menu.performActionForItem(at: 2)
      #expect(desk.hand.clipboard.string(forType: .string) == "Ellis")
    }
  }

  // MARK: The highlighter

  @Test("The highlighter covers whole words from line to line, and follows them when it is changed")
  func highlighting() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("d")
      var options = desk.model.options
      options.draw.shape = .highlighter
      desk.model.setOptions(options)
      desk.hand.wait { !desk.desk.wordsAreMissing }
      desk.hand.drag(from: desk.hand.onPage(0, 192, 526), to: desk.hand.onPage(0, 130, 539))
      let mark = try #require(desk.marks().first)
      guard case .highlight(let words) = mark.kind else {
        return #expect(Bool(false), "it made \(mark.kind)")
      }
      #expect(desk.marks().count == 1 && mark.ink == .yellow && words.areas.count == 2)
      let text = try #require(desk.model.texts.text(on: desk.pages[0]))
      let letters = try #require(text.letters(under: words))
      #expect(text.text(of: letters, except: []) == "Nora Ellis, who will live there and look after")
      #expect(words.areas == text.areas(of: letters, except: []), "as high as the lines, and no higher")

      // Its end goes on to another word, and back over a whole line.
      desk.hand.press(.escape)
      desk.hand.click(desk.hand.onPage(0, 200, 526))
      #expect(desk.model.selectedMark == mark.id)
      let end = try #require(desk.marks()[0].handles[.end])
      desk.hand.drag(
        from: desk.hand.onPage(0, end.x, 792 - end.y), to: desk.hand.onPage(0, 100, 553))
      guard case .highlight(let longer) = desk.marks()[0].kind else { return }
      #expect(longer.areas.count == 3 && desk.model.packet.undoName == "Change Highlight")
      var recoloured = desk.model.options
      recoloured.draw.colour = .blue
      desk.model.setOptions(recoloured)
      #expect(desk.marks()[0].ink == .blue)
      desk.hand.press(.delete)
      #expect(desk.marks().isEmpty)
      for _ in 0..<4 { desk.hand.command("z") }
      #expect(desk.marks().isEmpty && !desk.model.packet.canUndo)
    }
  }

  @Test("With Option, or where no words are, the highlighter draws a free line")
  func freeHighlighting() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("d")
      var options = desk.model.options
      options.draw.shape = .highlighter
      desk.model.setOptions(options)
      desk.hand.wait { !desk.desk.wordsAreMissing }
      desk.hand.drag(
        from: desk.hand.onPage(0, 192, 526), to: desk.hand.onPage(0, 134, 539), flags: .option)
      desk.hand.drag(from: desk.hand.onPage(0, 200, 200), to: desk.hand.onPage(0, 300, 220))
      #expect(desk.marks().count == 2)
      for mark in desk.marks() {
        guard case .highlighter = mark.kind else { return #expect(Bool(false), "\(mark.kind)") }
      }
    }
  }

  @Test("What is selected is marked by its key, and by picking up the highlighter")
  func highlightingTheSelection() async throws {
    try await Desk.work(.agreement) { desk in
      desk.hand.wait { !desk.desk.wordsAreMissing }
      desk.hand.click(desk.hand.onPage(0, 205, 526), clicks: 2)
      desk.hand.command("h", .shift)
      #expect(desk.marks().count == 1 && desk.model.wordSelection == nil && desk.model.tool == nil)
      #expect(desk.marks()[0].ink == .yellow && desk.model.packet.undoName == "Highlight")
      // Draw is picked up with the pen in it. The words wait for the highlighter.
      desk.hand.click(desk.hand.onPage(0, 110, 539), clicks: 2)
      let word = try #require(desk.model.selectedText)
      desk.take("d")
      #expect(desk.model.tool == nil && desk.model.selectedText == word, "a letter lets them be")
      desk.hand.command("7")
      #expect(desk.model.selectedText == word && desk.marks().count == 1)
      var options = desk.model.options
      options.draw.shape = .highlighter
      desk.model.setOptions(options)
      #expect(desk.marks().count == 2 && desk.model.wordSelection == nil)
      // The highlighter itself takes them as soon as it is picked up, also with its letter.
      desk.hand.press(.escape)
      desk.hand.click(desk.hand.onPage(0, 400, 526), clicks: 2)
      desk.take("h")
      #expect(desk.marks().count == 3)
      desk.hand.press(.escape)
      desk.hand.click(desk.hand.onPage(0, 420, 539), clicks: 2)
      desk.hand.command("2")
      #expect(desk.marks().count == 3 && desk.model.wordSelection == nil)
      // Another shape in the menu is only that, whatever was drawn with last.
      desk.hand.press(.escape)
      desk.hand.click(desk.hand.onPage(0, 420, 552), clicks: 2)
      #expect(desk.hand.choose("Box"))
      #expect(desk.marks().count == 3 && desk.model.hasSelectedWords)
      #expect(desk.model.options.draw.shape == .box && desk.model.tool == .draw)
    }
  }

  @Test("Highlighted words can still be selected and copied, and a click picks the highlight")
  func wordsUnderHighlight() async throws {
    try await Desk.work(.agreement) { desk in
      desk.readWords()
      desk.hand.click(desk.hand.onPage(0, 205, 526), clicks: 3)
      desk.hand.command("h", .shift)
      let before = try #require(desk.marks().first)
      desk.hand.drag(from: desk.hand.onPage(0, 182, 526), to: desk.hand.onPage(0, 232, 526))
      #expect(desk.model.selectedText?.contains("Nora Ellis") == true, "\(desk.model.selectedText ?? "")")
      #expect(desk.marks() == [before], "it stays on its words")
      desk.hand.click(desk.hand.onPage(0, 205, 526))
      #expect(desk.model.selectedMark == before.id)
      desk.hand.click(desk.hand.onPage(0, 205, 526), clicks: 2)
      #expect(desk.model.selectedText == "Ellis")
      let menu = try #require(desk.hand.menu(at: desk.hand.onPage(0, 205, 526)))
      #expect(menu.items.map(\.title).contains("Copy"))
      menu.performActionForItem(at: menu.indexOfItem(withTitle: "Delete Highlight"))
      #expect(desk.marks().isEmpty)
    }
  }

  @Test("Highlights of one colour that overlap become one, when they are drawn or pulled")
  func overlappingHighlights() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("d")
      desk.set { $0.draw.shape = .highlighter }
      desk.readWords()
      let text = try #require(desk.model.texts.text(on: desk.pages[0]))
      @MainActor func words() -> [String] {
        desk.marks().compactMap(\.highlight).compactMap(text.letters(under:)).map {
          text.text(of: $0, except: [])
        }
      }
      @MainActor func mark(_ from: CGFloat, _ to: CGFloat) {
        desk.hand.drag(from: desk.hand.onPage(0, from, 526), to: desk.hand.onPage(0, to, 526))
      }
      mark(182, 212)
      let first = desk.marks()
      mark(205, 280)
      #expect(words() == ["Nora Ellis, who will live"])
      let areas = try #require(desk.marks().first?.highlight).areas
      #expect(areas.count == 1 && desk.model.packet.undoName == "Highlight")
      desk.hand.command("z")
      #expect(desk.marks() == first, "one step")

      mark(238, 280)
      #expect(words() == ["Nora Ellis,", "who will live"])
      desk.hand.press(.escape)
      desk.hand.click(desk.hand.onPage(0, 190, 526))
      let dot = try desk.dot(.end)
      desk.hand.drag(from: dot, to: desk.hand.onPage(0, 250, 526))
      #expect(words() == ["Nora Ellis, who will live"])
      desk.hand.command("z")
      #expect(words() == ["Nora Ellis,", "who will live"], "\(words())")
    }
  }

  @Test("Marking the same words again changes their colour and adds nothing")
  func highlightingTwice() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("d")
      desk.set { $0.draw.shape = .highlighter }
      desk.readWords()
      @MainActor func mark(to x: CGFloat) {
        desk.hand.drag(from: desk.hand.onPage(0, 182, 526), to: desk.hand.onPage(0, x, 526))
      }
      mark(to: 212)
      mark(to: 212)
      #expect(desk.marks().count == 1)
      desk.set { $0.draw.colour = .blue }
      mark(to: 260)
      #expect(desk.marks().map(\.ink) == [.blue], "the larger one takes its place")
      desk.hand.command("z")
      #expect(desk.marks().map(\.ink) == [.yellow])
    }
  }

  @Test("The highlighter takes the word that is clicked, and whole lines from beside them")
  func highlightingWords() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("d")
      desk.set { $0.draw.shape = .highlighter }
      desk.readWords()
      let text = try #require(desk.model.texts.text(on: desk.pages[0]))
      @MainActor func words() -> String? {
        guard case .highlight(let words) = desk.marks().last?.kind else { return nil }
        return text.letters(under: words).map { text.text(of: $0, except: []) }
      }
      let place = desk.hand.onPage(0, 190, 526)
      desk.hand.mouse(.leftMouseDown, place)
      let live = desk.desk.pageLayers[desk.pages[0].id]?.live.sublayers?.first as? InkLayer
      #expect(live?.path?.isEmpty == false, "it is shown as soon as the button is down")
      desk.hand.mouse(.leftMouseUp, place)
      #expect(words() == "Nora")
      desk.hand.click(place)
      #expect(desk.marks().count == 1 && desk.model.selectedMark == desk.marks()[0].id)
      // From the white space before the line, with a hand that isn't quite level.
      desk.hand.drag(from: desk.hand.onPage(0, 46, 537), to: desk.hand.onPage(0, 130, 541))
      #expect(words()?.hasPrefix("there and") == true, "\(words() ?? "nothing")")
    }
  }
}

extension WindowTests {
  // MARK: Several marks

  @Test("Marks picked with Command are moved, duplicated and deleted together")
  func severalMarks() async throws {
    try await Desk.work(.agreement) { desk in
      let boxes = [100.0, 200, 300].map { Mark.box(CGRect(x: $0, y: 560, width: 50, height: 30)) }
      for box in boxes { desk.model.add(box, to: desk.pages[0].id) }
      desk.hand.click(desk.hand.onPage(0, 100, 792 - 575))
      #expect(desk.model.selectedMark == boxes[0].id)
      desk.hand.click(desk.hand.onPage(0, 200, 792 - 575), flags: .command)
      desk.hand.click(desk.hand.onPage(0, 300, 792 - 575), flags: .command)
      desk.hand.click(desk.hand.onPage(0, 300, 792 - 575), flags: .command)
      #expect(desk.model.selectedMarks == [boxes[0].id, boxes[1].id] && desk.model.selected == nil)

      desk.hand.drag(
        from: desk.hand.onPage(0, 200, 792 - 575), to: desk.hand.onPage(0, 240, 792 - 575))
      #expect(desk.marks().map(\.frame.minX).map { $0.rounded() } == [140, 240, 300])
      desk.hand.press(.up, flags: .shift)
      desk.hand.press(.right)
      #expect(desk.marks()[0].frame.isNear(CGRect(x: 141, y: 570, width: 50, height: 30)))
      #expect(desk.marks()[1].frame.isNear(CGRect(x: 241, y: 570, width: 50, height: 30)))
      desk.hand.command("z")
      #expect(desk.marks()[1].frame.isNear(CGRect(x: 240, y: 560, width: 50, height: 30)))
      desk.hand.command("z")
      #expect(desk.marks() == boxes)

      desk.hand.command("d")
      #expect(desk.marks().count == 5 && desk.model.selectedMarks.count == 2)
      #expect(desk.model.selectedMarks.isDisjoint(with: boxes.map(\.id)))
      desk.hand.press(.delete)
      #expect(desk.marks() == boxes && desk.model.selectedMarks.isEmpty)
      // A click on one of several picks only that one, and one beside them with Command changes
      // nothing.
      desk.hand.click(desk.hand.onPage(0, 100, 792 - 575), flags: .command)
      desk.hand.click(desk.hand.onPage(0, 200, 792 - 575), flags: .command)
      desk.hand.click(desk.hand.onPage(0, 270, 792 - 500), flags: .command)
      #expect(desk.model.selectedMarks.count == 2)
      desk.hand.click(desk.hand.onPage(0, 200, 792 - 575))
      #expect(desk.model.selectedMarks == [boxes[1].id])
    }
  }

  @Test("Marks that are moved together stop together at the edge of the paper")
  func severalAtTheEdge() async throws {
    try await Desk.work(.agreement) { desk in
      let boxes = [60.0, 200].map { Mark.box(CGRect(x: $0, y: 560, width: 50, height: 30)) }
      for box in boxes { desk.model.add(box, to: desk.pages[0].id) }
      let edge = desk.hand.onPage(0, 200, 792 - 575)
      desk.hand.click(desk.hand.onPage(0, 60, 792 - 575))
      desk.hand.click(edge, flags: .command)
      @MainActor func places() -> [CGFloat] { desk.marks().map { $0.frame.minX.rounded() } }
      desk.hand.drag(from: edge, to: desk.hand.onPage(0, -200, 792 - 560))
      #expect(places() == [0, 140])
      #expect(desk.marks().allSatisfy { abs($0.frame.minY - 545) < 1 }, "along the edge they go on")
      desk.hand.command("z")
      #expect(places() == [60, 200])
      // With the keys too, and what was pressed in vain doesn't have to be taken back.
      for _ in 0..<9 { desk.hand.press(.left, flags: .shift) }
      #expect(places() == [0, 140])
      for _ in 0..<3 { desk.hand.press(.right) }
      #expect(places() == [3, 143])
      desk.hand.press(.left, flags: .shift)
      desk.hand.press(.right)
      #expect(places() == [1, 141])
    }
  }

  @Test("A highlight stays on its words: nothing offers to move, copy or duplicate it")
  func highlightsStay() async throws {
    try await Desk.work(.agreement) { desk in
      desk.readWords()
      desk.hand.click(desk.hand.onPage(0, 205, 526), clicks: 2)
      desk.hand.command("h", .shift)
      let before = desk.marks()
      desk.hand.click(desk.hand.onPage(0, 205, 526))
      #expect(desk.model.selectedMark == before.first?.id)
      desk.hand.command("d")
      desk.hand.command("c")
      desk.hand.command("v")
      #expect(desk.marks() == before && !desk.hand.choose("Duplicate") && !desk.hand.choose("Cut"))

      // Together with a box, it is only about the box.
      let box = Mark.box(CGRect(x: 100, y: 560, width: 50, height: 30))
      desk.model.add(box, to: desk.pages[0].id)
      desk.hand.click(desk.hand.onPage(0, 100, 792 - 575), flags: .command)
      #expect(desk.model.selectedMarks.count == 2)
      desk.hand.command("d")
      #expect(desk.marks().map(\.spokenName) == ["Highlight", "Box", "Box"])
      desk.hand.command("z")
      desk.model.select(box.id)
      desk.model.pick(before[0].id)
      desk.hand.command("x")
      #expect(desk.marks() == before)
      desk.hand.command("v")
      #expect(desk.marks().map(\.spokenName) == ["Highlight", "Box"])

      let parts = desk.desk.accessibility.elements[0].accessibilityChildren() ?? []
      @MainActor func actions(_ name: String) -> [String]? {
        parts.compactMap { $0 as? NSAccessibilityElement }
          .first { $0.accessibilityLabel() == name }?.accessibilityCustomActions()?.map(\.name)
      }
      #expect(actions("Highlight") == ["Delete"])
      #expect(actions("Box") == ["Move left", "Move right", "Move up", "Move down", "Delete"])
    }
  }

  @Test("Marks are copied to another page and another document, without what they covered")
  func pastingMarks() async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      let engines = Engines.samples()
      let windows = Windows(engines: engines, person: Person(engines.keeper))
      let first = Hand(windows)
      first.open(files.agreement)
      let page = first.model.packet.pages[0].id
      let box = Mark.box(CGRect(x: 100, y: 560, width: 50, height: 30))
      let black = Mark.blackout(CGRect(x: 66, y: 104, width: 140, height: 26), text: "5550104728")
      first.model.add(box, to: page)
      first.model.add(black, to: page)
      first.click(first.onPage(0, 100, 792 - 575))
      first.model.pick(black.id)
      first.command("c")
      let data = try #require(first.clipboard.data(forType: DocumentWindowController.marks))
      #expect(!String(decoding: data, as: UTF8.self).contains("5550104728"))
      #expect(first.clipboard.string(forType: .string) == nil)

      // On the same page beside it, and on the next one in the same place.
      first.command("v")
      #expect(first.model.packet.pages[0].marks.count == 4)
      #expect(first.model.packet.pages[0].marks[2].frame == box.frame.offsetBy(dx: 12, dy: -12))
      first.model.go(to: first.model.packet.pages[1].id)
      first.waitUntilSharp()
      first.wait { !first.desk.wordsAreMissing }
      first.command("v")
      #expect(first.model.packet.pages[1].marks.map(\.frame) == [box.frame, black.frame])
      #expect(first.model.packet.pages[1].marks[1].blackout?.text != "5550104728")
      first.command("z")
      #expect(first.model.packet.pages[1].marks.isEmpty, "one step")

      let second = Hand(windows)
      second.open(files.statement)
      #expect(!second.choose("Paste"))
      second.clipboard.clearContents()
      second.clipboard.setData(data, forType: DocumentWindowController.marks)
      second.command("v")
      #expect(
        second.model.packet.pages[0].marks.count == 2 && second.model.selectedMarks.count == 2)
      // Something that isn't a mark changes nothing.
      second.clipboard.clearContents()
      second.clipboard.setData(Data("[{}]".utf8), forType: DocumentWindowController.marks)
      second.command("v")
      #expect(second.model.packet.pages[0].marks.count == 2)
      second.model.choose(nil)
      second.model.select(second.model.packet.pages[0].marks[0].id)
      second.command("x")
      #expect(second.model.packet.pages[0].marks.count == 1)
      first.close()
      second.close()
    }
  }
}
