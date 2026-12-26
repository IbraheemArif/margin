import AppKit
import DeskKit
import MarginCore
import PDFKit
import Testing

@testable import MarginApp
@testable import MarginUI

/// Some of the pages become a PDF of their own, and others the next one.
extension WindowTests {
  /// The middle of a page, by its number.
  @MainActor
  private func page(_ number: Int, _ desk: Desk) throws -> CGPoint {
    let frame = try #require(desk.hand.frame(of: "Page \(number)"), "page \(number)")
    return CGPoint(x: frame.midX, y: frame.midY)
  }

  @MainActor
  private func picked(_ desk: Desk) -> [Int] {
    desk.model.numbers(of: desk.model.picking?.pages.map { $0 } ?? []).sorted()
  }

  /// Presses *Pick pages* in the toolbar, and waits until all of them are there.
  ///
  /// - Parameter isNarrow: There is no room for it in the toolbar, and it has to be in the list at the end.
  @MainActor
  func begin(_ desk: Desk, isNarrow: Bool = false) throws {
    if isNarrow {
      #expect(desk.hand.frame(of: "Pick pages") == nil)
      let items = try further(desk)
      try #require(items.map(\.title) == ["Pick Pages for a New PDF…", "Page Numbers…", "Watermark…"])
      items[0].action()
    } else {
      #expect(desk.hand.press("Pick pages"))
    }
    desk.hand.settle(0.4)
    #expect(desk.model.gridIsOpen && desk.model.picking != nil)
  }

  /// The last look, and then the window of the Mac that asks for the place, or the folder for finished PDFs if there is
  /// one. Returns the file.
  @MainActor
  private func save(_ desk: Desk, click: (String) -> Void) throws -> URL {
    let (hand, model) = (desk.hand, desk.model)
    click("Save as PDF…")
    #expect(hand.wait(40) { model.copyToSend != nil })
    if let folder = Settled.finished.folder {
      let place = FinishedPDFs.documents.appending(path: folder.name)
      let before = Set(try FileManager.default.contentsOfDirectory(atPath: place.path))
      click("Save in “\(folder.name)”")
      #expect(hand.wait(20) { model.sheet == nil && !model.isSaving })
      hand.settle(0.5)
      let after = Set(try FileManager.default.contentsOfDirectory(atPath: place.path))
      let name = try #require(after.subtracting(before).first)
      return place.appending(path: name)
    }
    // The question where finished PDFs go has tests of its own. Here it was answered: each time.
    if Settled.finished.place == .notAsked { Settled.finished.place = .eachTime }
    var panel: NSSavePanel?
    hand.controller.onPanel = { panel = $0 }
    click("Save…")
    let name = try #require(panel?.nameFieldStringValue)
    let file = desk.files.folder.appending(path: name)
    // As the Mac's own button there does, which is one click more.
    hand.save(to: file)
    hand.controller.onAnswer?(.cancel)
    hand.settle(0.5)
    return file
  }

  @Test(
    "Two PDFs for two people, with the mouse alone, and fewer clicks with a folder for finished PDFs",
    arguments: [false, true])
  func twoPeople(hasFolder: Bool) async throws {
    try await Desk.report(9, size: Measure.openingWindow) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let before = desk.pages
      if hasFolder {
        FinishedPDFs.documents = desk.files.folder.appending(path: "Documents")
        try FileManager.default.createDirectory(at: FinishedPDFs.documents, withIntermediateDirectories: true)
        try Settled.finished.useNow(FinishedPDFs.documents.appending(path: "margin"))
      }
      var clicks = 0
      @MainActor func click(_ name: String) {
        clicks += 1
        #expect(hand.press(name), "\(name)")
      }
      @MainActor func pick(_ numbers: [Int]) throws {
        for number in numbers {
          clicks += 1
          hand.click(try self.page(number, desk))
        }
      }

      click("Pick pages")
      hand.settle(0.4)
      #expect(hand.frame(of: "Save as PDF…") != nil && model.pagesPicked == nil)
      try pick([1, 2, 3])
      #expect(self.picked(desk) == [1, 2, 3] && model.pickedNumbers == "1-3")
      let first = try self.save(desk, click: click)
      // The Mac's own button.
      if !hasFolder { clicks += 1 }
      #expect(first.lastPathComponent == "Report, pages 1–3.pdf")

      // Back among all pages, with nothing picked and ready for the next one.
      #expect(model.sheet == nil && model.gridIsOpen && model.picking == Picking(said: "Saved: “Report, pages 1–3”"))
      if hasFolder {
        // Where it went can't be seen there, and only the message says it, with the way to it.
        #expect(model.message?.title == "Saved in the folder “margin”." && model.message?.detail == nil)
        #expect(model.message?.action == Words.current.finished.show)
        // It lies under the question, and covers nothing there.
        hand.settle(0.4)
        let show = try #require(hand.frame(of: Words.current.finished.show))
        for name in ["All", "None", "Done"] {
          let part = try #require(hand.frame(of: name), "\(name)")
          #expect(!show.intersects(part), "\(name)")
        }
      } else {
        #expect(model.message?.title.hasPrefix("Saved as “Report, pages 1–3” in “") == true)
        #expect(model.message?.action == Words.current.finished.show)
      }
      #expect(hand.controller.stage?.isInGrid == true)
      try pick([1, 3, 7, 8, 9])
      let second = try self.save(desk, click: click)
      if !hasFolder { clicks += 1 }
      #expect(second.lastPathComponent == "Report, pages 1, 3, 7–9.pdf")
      #expect(clicks == (hasFolder ? 13 : 15))

      let texts = [first, second].map { file in
        let copy = PDFDocument(url: file)
        return (0..<(copy?.pageCount ?? 0)).map { copy?.page(at: $0)?.string?.prefix(6) ?? "" }
      }
      #expect(texts == [["Part 1", "Part 2", "Part 3"], ["Part 1", "Part 3", "Part 7", "Part 8", "Part 9"]])
      #expect(hand.press("Done") && !model.gridIsOpen && model.picking == nil)
      #expect(desk.pages.showTheSame(as: before) && !model.packet.canUndo && model.sentAt == nil)
    }
  }

  @Test("Shift picks a row, a drag everything it goes over, and a press beside the pages lets go of nothing")
  func pickingSeveral() async throws {
    try await Desk.report(9, size: CGSize(width: 900, height: 600)) { desk in
      let (hand, model) = (desk.hand, desk.model)
      try self.begin(desk, isNarrow: true)
      hand.click(try self.page(1, desk))
      // What is held down is asked of the keyboard itself, which nobody touches here.
      model.chooseInGrid(desk.pages[2].id, .extend)
      #expect(self.picked(desk) == [1, 2, 3])
      hand.settle(NSEvent.doubleClickInterval)
      hand.click(try self.page(2, desk))
      #expect(self.picked(desk) == [1, 3])
      // The second half of a double click doesn't take back what the first one did.
      hand.settle(NSEvent.doubleClickInterval)
      hand.click(try self.page(2, desk), clicks: 2)
      #expect(self.picked(desk) == [1, 2, 3])
      let place = try self.page(1, desk)
      let ground = CGPoint(x: 20, y: place.y)
      hand.click(ground)
      #expect(self.picked(desk) == [1, 2, 3])

      // From the ground over two pages and back from one of them, and what was picked before stays.
      #expect(hand.press("None") && self.picked(desk).isEmpty)
      hand.click(try self.page(4, desk))
      let second = try self.page(2, desk)
      hand.mouse(.leftMouseDown, ground)
      for x in stride(from: ground.x, through: second.x, by: 20) {
        hand.mouse(.leftMouseDragged, CGPoint(x: x, y: second.y))
        hand.settle(0.01)
      }
      #expect(self.picked(desk) == [1, 2, 4])
      for x in stride(from: second.x, through: place.x, by: -20) {
        hand.mouse(.leftMouseDragged, CGPoint(x: x, y: second.y))
        hand.settle(0.01)
      }
      hand.mouse(.leftMouseUp, CGPoint(x: place.x, y: place.y))
      hand.settle()
      #expect(self.picked(desk) == [1, 4])

      // At the edge the pages go on by themselves, and those that have scrolled away are picked as well.
      hand.mouse(.leftMouseDown, CGPoint(x: 20, y: place.y))
      for x in stride(from: CGFloat(20), through: 860, by: 30) {
        hand.mouse(.leftMouseDragged, CGPoint(x: x, y: 535))
        hand.settle(0.01)
      }
      hand.settle(2)
      #expect(self.picked(desk) == Array(1...9))
      // Escape puts back what was picked before the drag, and what is left of the drag does nothing.
      hand.press(.escape)
      #expect(self.picked(desk) == [1, 4] && model.picking != nil)
      hand.mouse(.leftMouseDragged, CGPoint(x: 400, y: 500))
      hand.mouse(.leftMouseUp, CGPoint(x: 400, y: 500))
      hand.settle()
      #expect(self.picked(desk) == [1, 4])
      #expect(hand.press("All") && self.picked(desk) == Array(1...9))
      #expect(!model.packet.canUndo, "nothing was moved")
    }
  }

  /// Goes into the first or the second field. A click there would wait in the Mac's own text view for a button that is let
  /// go of.
  @MainActor
  private func goInto(_ index: Int, _ desk: Desk) throws {
    let stage = try #require(desk.hand.controller.stage)
    let fields = stage.grid.keyPlaces.compactMap { $0 as? NSTextField }
      .sorted { $0.convert($0.bounds, to: nil).minY > $1.convert($1.bounds, to: nil).minY }
    try #require(fields.count == 2)
    desk.hand.window.makeFirstResponder(fields[index])
    desk.hand.settle(0.2)
    #expect(desk.isInField)
  }

  @Test("The numbers go along with the clicks and can be typed in, and what can't be understood is said")
  func typingNumbers() async throws {
    try await Desk.report(9, size: Measure.openingWindow) { desk in
      let (hand, model) = (desk.hand, desk.model)
      try self.begin(desk)
      hand.click(try self.page(2, desk))
      #expect(model.pickedNumbers == "2")
      try self.goInto(0, desk)
      hand.command("a")
      #expect(self.picked(desk) == [2], "in the field that is about the letters")
      hand.type("1-3, 7–")
      #expect(self.picked(desk) == [1, 2, 3, 7, 8, 9] && model.pickedNumbers == "1-3, 7–")
      hand.type("8, x")
      #expect(self.picked(desk) == [1, 2, 3, 7, 8] && model.pickProblem == .unreadable("x"))
      hand.press(.delete)
      hand.type("12")
      #expect(self.picked(desk) == [1, 2, 3, 7, 8] && model.pickProblem == .missing("12"))
      // Held down it deletes letters, and no pages.
      hand.press(.delete)
      hand.press(.delete, isHeld: true)
      #expect(model.pickProblem == nil && desk.pages.count == 9)
      hand.press(.enter)
      hand.settle(0.2)
      #expect(model.pickedNumbers == "1-3, 7-8" && !desk.isInField && hand.controller.stage?.isInGrid == true)
      // A click counts for more than what was typed.
      try self.goInto(0, desk)
      hand.command("a")
      hand.type("nothing")
      #expect(self.picked(desk).isEmpty && model.pickProblem != nil)
      hand.click(try self.page(5, desk))
      hand.settle(0.2)
      #expect(model.pickedNumbers == "5" && model.pickProblem == nil && !desk.isInField)

      // The name follows the pages until somebody gives one.
      #expect(model.nameOfPicked == "Report, page 5")
      try self.goInto(1, desk)
      hand.command("a")
      hand.type("For Nora")
      #expect(model.nameOfPicked == "For Nora")
      hand.press(.escape)
      hand.settle(0.2)
      #expect(!desk.isInField && model.picking != nil, "first only out of the field")
      hand.click(try self.page(6, desk))
      #expect(model.nameOfPicked == "For Nora" && model.usualNameOfPicked == "Report, pages 5–6")
      let file = try self.save(desk) { _ = hand.press($0) }
      #expect(file.lastPathComponent == "For Nora.pdf" && model.picking?.said == "Saved: “For Nora”")
      #expect(model.picking?.name == nil, "the next one is another one")
      hand.press(.escape)
      hand.settle(0.3)
      #expect(!model.gridIsOpen && model.picking == nil && desk.isOnPaper)
    }
  }

  @Test("With the keys pages are picked as they are chosen otherwise, and nothing changes the document")
  func pickingByKeyboard() async throws {
    try await Desk.report(5) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let before = desk.pages
      #expect(hand.choose("Pick Pages for a New PDF…"))
      hand.settle(0.4)
      #expect(hand.controller.stage?.isInGrid == true && !desk.isInField)
      hand.key(" ", code: 49)
      hand.press(.right)
      hand.press(.right)
      hand.press(.right, flags: .shift)
      #expect(self.picked(desk) == [1, 2, 3, 4], "Shift begins where a page was picked last")
      hand.key(" ", code: 49, isHeld: true)
      hand.key(" ", code: 49)
      #expect(self.picked(desk) == [1, 2, 3])
      hand.command("a")
      #expect(self.picked(desk) == [1, 2, 3, 4, 5] && model.selectedPages.isEmpty)

      hand.press(.delete)
      hand.command("\u{7F}")
      hand.press(.right, flags: .option)
      for name in [
        "Turn Page Right", "Turn Page Left", "Move Page Up", "Move Page Down", "Leave Out Page", "Delete Page",
        "Add Blank Page", "Save Page as PDF…", "Straighten",
      ] {
        #expect(!hand.choose(name), "\(name)")
      }
      let place = try self.page(2, desk)
      #expect(hand.menu(at: place)?.items.isEmpty != false, "there is no menu that would change it")
      #expect(desk.pages.showTheSame(as: before) && !model.packet.canUndo)

      hand.press(.enter)
      #expect(model.sheet == .lastLook(.working) && model.aim == .save && model.sendingOnly?.count == 5)
      hand.press(.escape)
      hand.settle(0.4)
      #expect(model.sheet == nil && self.picked(desk).count == 5, "whoever goes back still has them")
      hand.press(.escape)
      #expect(!model.gridIsOpen)
    }
  }

  @Test("While pages are picked, saving and sending are about them, from wherever they are asked for")
  func everyWayOutIsAboutThePickedPages() async throws {
    try await Desk.report(5) { desk in
      let (hand, model) = (desk.hand, desk.model)
      try self.begin(desk)
      // With none picked it is the document, as always.
      hand.command("s")
      #expect(hand.wait(20) { model.copyToSend?.pages.count == 5 })
      hand.press(.escape)
      hand.settle(0.4)
      hand.click(try self.page(2, desk))
      hand.click(try self.page(4, desk))
      let ids = [desk.pages[1].id, desk.pages[3].id]
      let menu: [String: () -> Void] = [
        "⌘S": { hand.command("s") }, "Send a copy": { hand.controller.sendCopy(nil) },
      ]
      for way in ["Send a copy", "⌘S", "Save as PDF…", "Send…"] {
        hand.settle(NSEvent.doubleClickInterval)
        if let command = menu[way] { command() } else { #expect(hand.press(way)) }
        #expect(hand.wait(20) { model.copyToSend?.pages.map(\.id) == ids }, "\(way)")
        hand.press(.escape)
        hand.settle(0.4)
      }
      hand.command("p")
      #expect(hand.wait(20) { hand.printed.last?.pages.map(\.id) == ids })

      // What was handed over is said where it began, and the document itself wasn't sent.
      #expect(hand.press("Send…") && hand.wait(20) { model.copyToSend != nil })
      #expect(hand.press("Send…"))
      let picker = try #require(hand.shared.last?.picker)
      #expect(picker.file.lastPathComponent == "Report, pages 2, 4.pdf")
      picker.sharingService(
        NSSharingService(title: "Test", image: NSImage(), alternateImage: nil) {}, didShareItems: [])
      #expect(model.picking == Picking() && model.sentAt == nil)
      #expect(model.message?.title.hasPrefix("Your copy was handed to ") == true)
    }
  }

  @Test("A page that was left out can be picked, says so, and has its number in the whole document")
  func pickingAPageLeftOut() async throws {
    try await Desk.report(5) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let ids = desk.pages.map(\.id)
      model.holdBack([ids[2]])
      try self.begin(desk)
      #expect(model.gridPages.map(\.id) == ids)
      hand.click(try self.page(3, desk))
      hand.click(try self.page(4, desk))
      #expect(model.pickedNumbers == "3-4" && model.nameOfPicked == "Report, pages 3–4")
      let file = try self.save(desk) { _ = hand.press($0) }
      let copy = try #require(PDFDocument(url: file))
      #expect(copy.pageCount == 2 && copy.string?.contains("Part 3") == true)
      #expect(model.heldPages.map(\.id) == [ids[2]], "it is still left out")
      // What is undone under them isn't picked any more.
      model.insertBlankPage(after: ids[4])
      let new = desk.pages[4].id
      model.gridIsOpen = true
      model.beginPicking()
      model.pickPages([ids[0], new])
      model.undo()
      #expect(model.picking?.pages == [ids[0]])
    }
  }

  @Test("A page that is left out after it was picked isn't picked any more, unless somebody picks it again")
  func leftOutAfterItWasPicked() async throws {
    try await Desk.report(5) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let ids = desk.pages.map(\.id)
      try self.begin(desk)
      for number in 1...3 { hand.click(try self.page(number, desk)) }
      hand.press(.escape)
      hand.settle(0.3)
      model.holdBack([ids[1]])
      try self.begin(desk)
      #expect(self.picked(desk) == [1, 3] && model.leftOutButPicked.isEmpty)

      // On purpose, and then it stays picked for the next time.
      hand.click(try self.page(2, desk))
      #expect(self.picked(desk) == [1, 2, 3] && model.leftOutButPicked == [2])
      hand.press(.escape)
      hand.settle(0.3)
      try self.begin(desk)
      #expect(self.picked(desk) == [1, 2, 3] && model.leftOutButPicked == [2])
      hand.press(.escape)
      hand.settle(0.3)

      // One that was put back and left out once more was left out after it was picked.
      model.putBack(ids[1])
      try self.begin(desk)
      #expect(self.picked(desk) == [1, 2, 3] && model.leftOutButPicked.isEmpty)
      hand.press(.escape)
      hand.settle(0.3)
      model.holdBack([ids[1]])
      try self.begin(desk)
      #expect(self.picked(desk) == [1, 3])

      // And if that is undone before anybody picks again, nothing has happened.
      hand.press(.escape)
      hand.settle(0.3)
      model.holdBack([ids[2]])
      model.undo()
      try self.begin(desk)
      #expect(self.picked(desk) == [1, 3])
    }
  }
  @Test("All means the pages that go, and never one that was left out")
  func pickingAllWithoutTheOneLeftOut() async throws {
    try await Desk.report(3) { desk in
      let (hand, model) = (desk.hand, desk.model)
      model.holdBack([desk.pages[1].id])
      try self.begin(desk)
      #expect(hand.press("All") && self.picked(desk) == [1, 3] && model.pickedNumbers == "1, 3")
      #expect(hand.press("None") && self.picked(desk).isEmpty)
      hand.command("a")
      #expect(self.picked(desk) == [1, 3], "Select All")
      for typed in ["all", "1-3", "1-", "-3"] {
        try self.goInto(0, desk)
        hand.command("a")
        hand.type("2")
        #expect(self.picked(desk) == [2] && model.leftOutButPicked == [2], "its own number picks it")
        hand.command("a")
        hand.type(typed)
        #expect(self.picked(desk) == [1, 3], "\(typed)")
        hand.press(.enter)
        hand.settle(0.2)
      }
      // A row that is picked with Shift goes past it as well.
      #expect(hand.press("None"))
      hand.click(try self.page(1, desk))
      hand.click(try self.page(3, desk), flags: .shift)
      #expect(self.picked(desk) == [1, 3])

      let file = try self.save(desk) { _ = hand.press($0) }
      let data = try Data(contentsOf: file)
      let copy = try #require(PDFDocument(data: data))
      #expect(copy.pageCount == 2 && copy.string?.contains("Part 1") == true && copy.string?.contains("Part 3") == true)
      #expect(copy.string?.contains("Part 2") == false && data.range(of: Data("Part 2".utf8)) == nil)

      // Its own number picks it, and so does a click. Then the foot says so.
      hand.click(try self.page(1, desk))
      try self.goInto(0, desk)
      hand.command("a")
      hand.type("all, 2")
      #expect(self.picked(desk) == [1, 2, 3] && model.leftOutButPicked == [2])
      hand.press(.enter)
      hand.settle(0.2)
      try self.goInto(0, desk)
      #expect(model.pickedNumbers == "1-2, 3", "read again it means the same")
      hand.press(.escape)
      #expect(hand.press("None"))
      hand.click(try self.page(2, desk))
      #expect(self.picked(desk) == [2] && model.leftOutButPicked == [2])
    }
    let count = Words.current.picking.count
    #expect(count(14, [6]) == "14 pages, with page 6 that you left out")
    #expect(count(14, [6, 9]) == "14 pages, with pages 6 and 9 that you left out")
    #expect(count(90, Array(stride(from: 2, to: 18, by: 2))) == "90 pages, with 8 pages that you left out")
    #expect(count(1, [6]) == "1 page, which you left out" && count(2, [6, 7]) == "2 pages, which you left out")
    #expect(count(1, []) == "1 page" && count(0, []) == "No page picked yet")
  }

  @Test("What is blacked out is gone from the new PDF, also on a page that was left out, and is looked for in it")
  func pickingBlackPages() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      desk.take("b")
      hand.drag(from: hand.onPage(0, 183, 526), to: hand.onPage(0, 212, 526))
      #expect(desk.marks().compactMap { $0.blackout?.text } == ["Nora Ellis,"])
      model.holdBack([desk.pages[0].id])
      try self.begin(desk)
      hand.click(try self.page(1, desk))
      let file = try self.save(desk) { _ = hand.press($0) }
      let data = try Data(contentsOf: file)
      let copy = try #require(PDFDocument(data: data))
      #expect(copy.pageCount == 1 && copy.string?.contains("Nora") == false && copy.string?.contains("Ellis") == false)
      #expect(copy.string?.isEmpty == false, "what isn't covered can still be found")
      #expect(data.range(of: Data("Nora Ellis".utf8)) == nil)

      // The name stands on page 2 as well, where nobody covered it. That is said before the PDF goes anywhere.
      hand.click(try self.page(2, desk))
      #expect(hand.press("Save as PDF…"))
      #expect(hand.wait(40) { model.sheet != .lastLook(.working) })
      guard case .lastLook(.attention(let rows, let message, _)) = model.sheet else {
        return #expect(Bool(false), "\(model.sheet as Any)")
      }
      #expect(message.contains("can still be read on page 2") && rows.contains { $0.label == "Also written" })
      #expect(rows.first == LookRow("Pages", "1 of 3") && !rows.contains { $0.label == "Left out" })
    }
  }

  @Test("The last look of the whole document names what is blacked out and which pages are left out")
  func lastLookNamesPagesLeftOut() async throws {
    try await Desk.report(5) { desk in
      let (hand, model) = (desk.hand, desk.model)
      @MainActor func rows() -> [LookRow] {
        model.send(aim: .save)
        let lines = model.lookLines
        #expect(hand.wait(40) { model.sheet != .lastLook(.working) })
        defer { model.closeSheet() }
        guard case .lastLook(.ready(let rows)) = model.sheet else { return [] }
        #expect(rows.map(\.label) == lines, "nothing moves when they come")
        return rows
      }
      #expect(!rows().contains { $0.label == "Blacked out" } && !rows().contains { $0.label == "Left out" })
      model.holdBack([desk.pages[3].id])
      #expect(rows().contains(LookRow("Left out", "Page 4")))
      model.holdBack([desk.pages[0].id])
      #expect(rows().contains(LookRow("Left out", "Pages 1 and 4")))
    }
  }

  @Test("A tool leaves the pages that are picked, the one that was in hand goes on, and so does a second press")
  func leavingThePicking() async throws {
    try await Desk.report(3) { desk in
      let (hand, model) = (desk.hand, desk.model)
      desk.take("d")
      try self.begin(desk)
      #expect(model.litPlace == .pickPages && model.litTool == .draw)
      hand.settle(NSEvent.doubleClickInterval)
      #expect(hand.press("Draw") && model.picking == nil && !model.gridIsOpen && model.litPlace == .tool(.draw))
      hand.settle(NSEvent.doubleClickInterval)
      try self.begin(desk)
      hand.settle(NSEvent.doubleClickInterval)
      #expect(hand.press("Pick pages") && !model.gridIsOpen && model.litTool == .draw)
      hand.settle(NSEvent.doubleClickInterval)
      try self.begin(desk)
      #expect(hand.press("Select") && !model.gridIsOpen && model.litTool == .select)
      hand.settle(NSEvent.doubleClickInterval)
      try self.begin(desk)
      #expect(hand.press("Numbers") && !model.gridIsOpen && model.labels != nil)
      // Find and everything else that is about the paper does the same.
      hand.settle(NSEvent.doubleClickInterval)
      try self.begin(desk)
      #expect(model.labels == nil)
      hand.command("f")
      #expect(model.picking == nil && !model.gridIsOpen)
    }
  }

  @Test("What was picked is there again the next time, until None or a finished PDF")
  func pickingIsRemembered() async throws {
    try await Desk.report(5) { desk in
      let (hand, model) = (desk.hand, desk.model)
      try self.begin(desk)
      hand.click(try self.page(2, desk))
      hand.click(try self.page(4, desk))
      #expect(hand.press("Cancel") && !model.gridIsOpen && model.picking == nil)
      model.delete(pages: [desk.pages[3].id])
      hand.settle(NSEvent.doubleClickInterval)
      try self.begin(desk)
      #expect(self.picked(desk) == [2], "the other one is gone")
      #expect(hand.press("None"))
      hand.press(.escape)
      hand.settle(NSEvent.doubleClickInterval)
      try self.begin(desk)
      #expect(self.picked(desk).isEmpty)
    }
  }

  @Test("Pages that are picked are found by name, and say that they are")
  func pickingByName() async throws {
    try await Desk.report(3) { desk in
      let (hand, model) = (desk.hand, desk.model)
      model.holdBack([desk.pages[1].id])
      try self.begin(desk)
      for name in ["All", "None", "Cancel", "Save as PDF…", "Send…"] { #expect(hand.frame(of: name) != nil, "\(name)") }
      #expect(hand.frame(of: "Turn") == nil && !hand.perform("Move down", on: "Page 1"))
      #expect(hand.press("Page 2"))
      #expect(self.picked(desk) == [2])
    }
  }
}

// The last look beside the pages it is about.
extension WindowTests {
  /// The numbers of the pages whose paper can be seen from top to bottom, and how far all of them are scrolled. Nothing is
  /// found by name while a sheet is open, so this asks the list and the arithmetic of its places.
  @MainActor private func wholePages(_ desk: Desk) throws -> (numbers: [Int], columns: Int, offset: CGFloat) {
    func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
    let stage = try #require(desk.hand.controller.stage)
    let lists = all(stage.grid).compactMap { $0 as? NSScrollView }
    let list = try #require(lists.max { $0.frame.height < $1.frame.height })
    let (view, pages) = (list.documentVisibleRect, desk.model.gridPages)
    let widths: ClosedRange<CGFloat> = desk.model.pagesSize == .large ? 230...300 : 168...220
    let width = try #require(list.documentView).frame.width - 80
    let layout = GridPlaces().layout(of: pages, width: width, widths: widths)
    let seen = pages.indices.filter {
      guard let place = layout.frame($0)?.offsetBy(dx: 0, dy: 28) else { return false }
      let number = GridLayout.overNumber + GridLayout.number
      return place.minY >= view.minY && place.maxY - number <= view.maxY
    }
    return (seen.map { $0 + 1 }, layout.columns, view.minY)
  }

  @Test(
    "The last look for some pages has the first of them in view beside it, and afterwards all lie as before",
    arguments: [Measure.smallestWindow, CGSize(width: 1280, height: 800), Measure.openingWindow], [true, false])
  func theirPagesBesideTheLook(_ size: CGSize, isPicking: Bool) async throws {
    try await Desk.report(30, size: size) { desk in
      let (hand, model) = (desk.hand, desk.model)
      hand.choose(isPicking ? "Pick Pages for a New PDF…" : "All Pages")
      hand.settle(0.6)
      for _ in 0..<20 { hand.press(.right) }
      hand.key(" ", code: 49)
      hand.press(.right)
      hand.key(" ", code: 49)
      hand.settle(0.4)
      let before = try self.wholePages(desk)
      #expect(before.numbers.contains(21))
      for _ in 0..<2 {
        #expect(hand.press("Save as PDF…"))
        #expect(hand.wait(20) { model.copyToSend != nil })
        #expect(model.copyToSend?.pages.count == 2)
        hand.settle(0.8)
        let beside = try self.wholePages(desk)
        #expect(beside.columns < before.columns && beside.numbers.contains(21), "\(before) \(beside)")
        hand.press(.escape)
        hand.settle(0.8)
        let after = try self.wholePages(desk)
        // The Mac puts them on whole pixels.
        #expect(
          after.numbers == before.numbers && abs(after.offset - before.offset) < 1, "\(before) \(after)")
      }
    }
  }
}
