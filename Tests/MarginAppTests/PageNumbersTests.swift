import AppKit
import DeskKit
import MarginCore
import Testing

@testable import MarginApp
@testable import MarginUI

/// Page numbers and a watermark in a real window: chosen in the margin while the pages show them, put on in one step,
/// and one thing afterwards.
extension WindowTests {
  @Test("The margin is the panel for page numbers, and the pages show them live, but nothing is added before Add")
  func numbersAreTriedLive() async throws {
    try await Desk.work(.agreement) { desk in
      let (model, hand) = (desk.model, desk.hand)
      let count = desk.pages.count
      #expect(hand.press("Numbers"))
      hand.settle(0.3)
      #expect(model.marginIsOpen && hand.frame(of: "Add to \(count) pages") != nil)
      #expect(desk.pages.allSatisfy { $0.number != nil } && model.packet.labels.isEmpty && !model.packet.canUndo)
      model.labels?.choose(.pageOfAll)
      #expect(desk.pages.map { $0.number?.note?.text } == (1...count).map { "Page \($0) of \(count)" })
      model.labels?.pages = .allButFirst
      #expect(desk.pages[0].number == nil && desk.pages[1].number?.note?.text == "Page 2 of \(count)")
      hand.settle(0.2)
      #expect(hand.frame(of: "Add to \(count - 1) pages") != nil)
      #expect(hand.press("Cancel"))
      #expect(model.labels == nil && desk.pages.allSatisfy { $0.number == nil } && !model.packet.canUndo)
      // Escape is Cancel as well.
      model.beginLabels(.numbers)
      hand.press(.escape)
      #expect(model.labels == nil && desk.pages.allSatisfy { $0.number == nil })
    }
  }

  @Test("Numbers are added in one step, and a click on any of them opens all of them to be changed or removed")
  func numbersAreOneThing() async throws {
    try await Desk.work(.agreement) { desk in
      let (model, hand) = (desk.model, desk.hand)
      let count = desk.pages.count
      model.beginLabels(.numbers)
      hand.settle(0.2)
      #expect(hand.press("Add to \(count) pages"))
      #expect(model.labels == nil && model.packet.undoName == "Add Page Numbers")
      #expect(desk.pages.allSatisfy { $0.number != nil && $0.marks.isEmpty })
      try clickNumber(of: 1, desk)
      #expect(model.labels?.kind == .numbers && model.labelsAreThere && model.marginIsOpen)
      hand.settle(0.2)
      #expect(hand.frame(of: "Remove page numbers") != nil)
      model.labels?.side = .outside
      #expect(hand.press("Change \(count) pages") && model.packet.undoName == "Change Page Numbers")
      let width = desk.pages[1].size.width
      #expect(try #require(desk.pages[1].number?.frame.minX) < width / 4)
      #expect(try #require(desk.pages[0].number?.frame.maxX) > width * 3 / 4)
      hand.command("z")
      #expect(abs(try #require(desk.pages[1].number?.frame.midX) - width / 2) < 1)
      try clickNumber(of: 0, desk)
      hand.settle(0.2)
      #expect(hand.press("Remove page numbers"))
      #expect(desk.pages.allSatisfy { $0.number == nil } && model.packet.undoName == "Remove Page Numbers")
      hand.command("z")
      #expect(desk.pages.allSatisfy { $0.number != nil } && model.labels == nil)
      // With another tool in hand a click is for that tool.
      desk.take("t")
      try clickNumber(of: 0, desk)
      #expect(model.labels == nil)
    }
  }

  @MainActor private func clickNumber(of page: Int, _ desk: Desk) throws {
    let frame = try #require(desk.pages[page].number?.frame)
    let height = desk.pages[page].size.height
    desk.scroll(page, height - frame.midY, to: 400)
    desk.hand.settle(NSEvent.doubleClickInterval)
    desk.hand.click(desk.hand.onPage(page, frame.midX, height - frame.midY))
    desk.hand.settle(0.1)
  }

  @Test("Numbers follow when pages are moved, added and left out, on the paper as well")
  func numbersFollowThePages() async throws {
    try await Desk.work(.agreement) { desk in
      let model = desk.model
      model.beginLabels(.numbers)
      model.labels?.choose(.ofAll)
      model.putLabels()
      let count = desk.pages.count
      model.holdBack([desk.pages[0].id])
      #expect(desk.pages.map { $0.number?.note?.text } == (1..<count).map { "\($0) of \(count - 1)" })
      model.insertBlankPage(after: desk.pages.last?.id)
      #expect(desk.pages.last?.number?.note?.text == "\(count) of \(count)")
    }
  }

  @Test("What was chosen last is offered the next time, and the font of the page is matched")
  func lastChoiceIsOffered() async throws {
    try await Desk.work(.agreement) { desk in
      let model = desk.model
      model.beginLabels(.numbers)
      #expect(model.labels?.matchesPage == true)
      let font = try #require(desk.pages[0].number?.note?.look?.font)
      #expect(model.labels?.font == font && font != "Georgia")
      model.labels?.choose(.romanUpper)
      model.labels?.side = .right
      model.labels?.edge = .top
      model.putLabels()
      #expect(desk.pages[1].number?.note?.text == "II")
      model.beginLabels(.numbers)
      model.removeLabels()
      // Every document begins with it, too: it is kept among the settings.
      model.beginLabels(.numbers)
      let labels = try #require(model.labels)
      #expect(labels.format == .romanUpper && labels.side == .right && labels.edge == .top && !model.labelsAreThere)
      #expect(desk.pages[0].number?.note?.text == "I" && model.packet.labels.isEmpty)
    }
  }

  @Test("A watermark is chosen in the same panel, is taken near its middle, and is in the copy as the pages show it")
  func watermarkAndCopies() async throws {
    try await Desk.work(.agreement) { desk in
      let (model, hand) = (desk.model, desk.hand)
      #expect(hand.press("Watermark"))
      hand.settle(0.3)
      #expect(model.labels?.words == "DRAFT" && hand.frame(of: "Watermark") != nil)
      #expect(desk.pages.allSatisfy { $0.watermark != nil } && model.packet.labels.isEmpty)
      model.labels?.isAcross = false
      model.labels?.strength = .strong
      model.putLabels()
      #expect(model.packet.undoName == "Add Watermark" && model.packet.labels.watermark?.strength == 0.3)
      let frame = try #require(desk.pages[0].watermark?.frame)
      let height = desk.pages[0].size.height
      desk.scroll(0, height - frame.midY, to: 400)
      hand.settle(NSEvent.doubleClickInterval)
      hand.click(hand.onPage(0, frame.midX, height - frame.midY))
      #expect(model.labels?.kind == .watermark && model.labelsAreThere)
      // Changed in the margin, and a copy asked for without *Change*.
      model.labels?.words = "FINAL"
      model.send(aim: .save)
      #expect(model.labels == nil && model.packet.undoName == "Change Watermark")
      #expect(hand.wait(40) { model.checked != nil })
      let copy = try #require(model.checked)
      #expect(copy.pages.allSatisfy { $0.watermark?.stampWords == "FINAL" })
      hand.press(.escape)
    }
  }

  @Test(
    "While numbers or a watermark are chosen, the row under the toolbar says what to do instead of a tool's options")
  func panelHasAHint() async throws {
    try await Desk.work(.agreement) { desk in
      let (model, hand) = (desk.model, desk.hand)
      let words = Words.current.labels
      let thin = LineWidth.thin.name
      desk.take("d")
      hand.settle(0.2)
      #expect(hand.frame(of: thin) != nil)
      #expect(hand.press("Numbers"))
      hand.settle(0.3)
      #expect(ToolbarPart.hint(for: model) == words.numbersHint && hand.frame(of: thin) == nil)
      #expect(hand.press("Watermark"))
      hand.settle(0.3)
      #expect(ToolbarPart.hint(for: model) == words.watermarkHint && hand.frame(of: thin) == nil)
      model.cancelLabels()
      hand.settle(0.3)
      #expect(ToolbarPart.hint(for: model) == Words.current.tools.moments(.nothingAdded))
    }
  }

  enum GoingOn: CaseIterable, Sendable {
    case tool, second, otherPanel, pickPages, findPrivate, crop, closedMargin, send, print, split, dragOut, revert,
      closed

    /// Pages leave, and they leave as they are seen.
    var isWayOut: Bool { [.send, .print, .split, .dragOut].contains(self) }
  }

  @Test(
    "Whoever goes on without Add keeps what was chosen, in one step, and nothing that was only looked at. What leaves is as it is seen",
    arguments: GoingOn.allCases, [true, false])
  func goingOnWithoutAdd(_ way: GoingOn, isChosen: Bool) async throws {
    try await Desk.work(.agreement) { desk in
      let (model, hand) = (desk.model, desk.hand)
      #expect(hand.press("Numbers"))
      hand.settle(0.2)
      #expect(desk.pages[0].number?.note?.text == "1" && !model.labelsAreChosen)
      if isChosen {
        model.labels?.choose(.pageOfAll)
        // Typed, and not shown on the pages yet.
        var typed = try #require(model.labels)
        typed.start = 4
        model.typeLabels(typed)
      }
      let shown = isChosen ? "Page 4 of" : "1"
      var left: [Page] = []
      switch way {
      case .tool: model.press(.text)
      case .second: model.press(ToolbarPlace.numbers)
      case .otherPanel: model.press(ToolbarPlace.watermark)
      case .pickPages: model.press(ToolbarPlace.pickPages)
      case .findPrivate: model.press(.findPrivate)
      case .crop: model.beginCropping()
      case .closedMargin: model.switchMargin()
      case .send: model.send(aim: .save)
      case .print: model.send(aim: .print)
      case .dragOut:
        let stage = try #require(hand.controller.stage)
        stage.carrier.windowUnder = { _ in -1 }
        stage.carrier.onHandOver = { left = $0 }
        #expect(stage.carryOut([desk.pages[0].id], to: .zero))
      case .split: model.split(.every(1), to: desk.files.folder.appending(path: "Parts"))
      case .revert:
        model.askToRevert()
        #expect((model.sheet == .revert) == isChosen, "without them there is nothing to go back from")
        if isChosen { #expect(model.revertWords.detail?.contains("numbers") == true) }
      case .closed:
        var isDone = false
        Task {
          await model.close()
          isDone = true
        }
        #expect(hand.wait { isDone })
      }
      #expect(model.labels?.kind == (way == .otherPanel ? .watermark : nil))
      let isKept = isChosen || way.isWayOut
      #expect((model.packet.labels.numbers != nil) == isKept)
      #expect(model.packet.undoName == (isKept ? "Add Page Numbers" : nil))
      let first = model.packetAsAdded.pages[0].number?.note?.text
      #expect(isKept ? first?.hasPrefix(shown) == true : first == nil)
      if way == .send {
        #expect(hand.wait(40) { model.checked != nil })
        #expect(model.checked?.pages.first?.number?.note?.text == first)
      }
      if way == .dragOut { #expect(left.first?.number?.note?.text == first) }
      if way != .otherPanel, way != .closed {
        #expect(desk.pages[0].number?.note?.text == first, "the pages say the same")
      }
      guard way != .closed else { return }
      if way == .split { #expect(hand.wait(40) { model.splitting == nil }) }
      if model.sheet != nil { model.closeSheet() }
      model.cancelLabels()
      model.leaveGrid()
      if isKept { model.undo() }
      #expect(model.packet.labels.isEmpty && desk.pages.allSatisfy { $0.number == nil } && !model.packet.canUndo)
    }
  }

  @Test("Looking at what is there already and going on is no step, and without its words it is taken off the pages")
  func goingOnWithoutAChange() async throws {
    try await Desk.work(.agreement) { desk in
      let model = desk.model
      model.beginLabels(.watermark)
      model.labels?.words = "  "
      model.press(.text)
      #expect(model.packet.labels.isEmpty && !model.packet.canUndo, "it was never on them")
      model.beginLabels(.watermark)
      model.labels?.words = "DRAFT"
      model.putLabels()
      model.beginLabels(.watermark)
      model.press(.text)
      #expect(model.packet.labels.watermark != nil && model.packet.undoName == "Add Watermark")
      model.beginLabels(.watermark)
      model.labels?.words = ""
      #expect(desk.pages.allSatisfy { $0.watermark == nil }, "as they show it")
      model.press(.select)
      #expect(model.packet.labels.isEmpty && model.packet.undoName == "Remove Watermark")
      model.undo()
      #expect(desk.pages.allSatisfy { $0.watermark != nil })
    }
  }

  @Test("Pages carried out of the window while the panel is open look as they are seen")
  func carriedPagesAreAsSeen() async throws {
    try await Desk.work(.agreement) { desk in
      let model = desk.model
      let stage = try #require(desk.hand.controller.stage)
      var handedOver: [Page] = []
      stage.carrier.windowUnder = { _ in -1 }
      stage.carrier.onHandOver = { handedOver = $0 }
      let count = desk.pages.count
      model.beginLabels(.numbers)
      model.labels?.choose(.page)
      model.putLabels()
      model.beginLabels(.numbers)
      model.labels?.choose(.pageOfAll)
      #expect(desk.pages[1].number?.note?.text == "Page 2 of \(count)")
      #expect(stage.carryOut([desk.pages[1].id], to: .zero))
      #expect(handedOver.map(\.id) == [desk.pages[1].id] && handedOver[0].number?.note?.text == "Page 2 of \(count)")
      #expect(model.labels == nil && model.packet.undoName == "Change Page Numbers")
      model.beginLabels(.watermark)
      #expect(desk.pages[0].watermark != nil)
      #expect(stage.carryOut([desk.pages[0].id], to: .zero))
      #expect(handedOver[0].watermark != nil && handedOver[0].number?.note?.text == "Page 1 of \(count)")
      #expect(model.labels == nil && model.packet.undoName == "Add Watermark" && desk.pages[0].watermark != nil)
    }
  }

  @Test("Revert takes the page numbers and the watermark away as well, and says so first")
  func revertTakesThemAway() async throws {
    try await Desk.work(.agreement) { desk in
      let model = desk.model
      #expect(!model.canRevert)
      model.beginLabels(.numbers)
      model.putLabels()
      #expect(model.canRevert && model.revertWords.detail == "The page numbers go. You can undo this.")
      model.beginLabels(.watermark)
      model.putLabels()
      #expect(model.revertWords.detail == "The page numbers and the watermark go. You can undo this.")
      model.revert()
      #expect(desk.hand.wait { model.packet.labels.isEmpty })
      #expect(desk.pages.allSatisfy { $0.number == nil && $0.watermark == nil } && !model.canRevert)
      desk.hand.command("z")
      #expect(desk.pages.allSatisfy { $0.number != nil && $0.watermark != nil })
    }
  }

  @Test("What is typed into the panel is shown on the pages once typing pauses, and Add takes it at once")
  func typingWaitsForAPause() async throws {
    try await Desk.work(.agreement) { desk in
      let (model, hand) = (desk.model, desk.hand)
      model.beginLabels(.numbers)
      hand.settle(0.2)
      var typed = try #require(model.labels)
      typed.words = "Page {n}"
      model.typeLabels(typed)
      #expect(model.labels?.words == "Page {n}" && desk.pages[0].number?.note?.text == "1")
      hand.settle(0.3)
      #expect(desk.pages[0].number?.note?.text == "Page 1")
      typed.words = "No. {n}"
      model.typeLabels(typed)
      model.putLabels()
      #expect(desk.pages[0].number?.note?.text == "No. 1" && model.packet.labels.numbers?.words == "No. {n}")
      hand.settle(0.3)
      #expect(desk.pages[0].number?.note?.text == "No. 1")
    }
  }

  @Test("Numbers on many pages are drawn on their small pictures as well")
  func smallPicturesShowTheNumbers() async throws {
    try await Desk.report(40) { desk in
      // The Mac that this runs on can be short of memory, and then only what is in view has a picture.
      PictureBudget.shared.follow(.normal)
      let pictures = desk.desk.pictures
      #expect(desk.hand.wait(30) { pictures.isComplete })
      let before = desk.pages.map(\.id).filter { pictures.images(of: $0).sharp != nil }
        .map { (id: $0, picture: pictures.images(of: $0).sharp) }
      #expect(before.count > 20)
      desk.model.beginLabels(.numbers)
      desk.model.putLabels()
      #expect(desk.hand.wait(10) { before.allSatisfy { pictures.images(of: $0.id).sharp != $0.picture } })
    }
  }

  @Test("New numbers make room for what is printed there, unless somebody says how far from the edge")
  func numbersNeverLieOnPrint() async throws {
    // The name of the firm stands where a number usually goes, and its own numbers at the right.
    let file = try CoverDesk.pdf((1...3).map { [("Foundry Lane Clinic", 252, 38), ("\($0)", 540, 38)] })
    try await Desk.work(.nothing) { desk in
      let hand = desk.hand
      try #require(hand.open(try desk.files.add(file, named: "Foot.pdf")))
      let model = desk.model
      @MainActor func isClear() -> Bool {
        desk.pages.allSatisfy { page in
          guard let frame = page.number?.frame else { return false }
          return !model.texts.words(on: page).contains { $0.area.intersects(frame) }
        }
      }
      model.beginLabels(.numbers)
      #expect(hand.wait { desk.pages.allSatisfy { model.texts.isRead($0) } && model.labelFacts.hasNumbers })
      #expect(hand.wait { isClear() } && model.labels?.distance != 36)
      model.labels?.side = .left
      #expect(model.labels?.distance == 36 && isClear(), "there is room where it was wished for")
      model.labels?.side = .centre
      #expect(isClear())
      model.putLabels()
      #expect(isClear() && Settled.labels(.numbers)?.distance == 36, "the next document has another foot")
      model.beginLabels(.numbers)
      model.labels?.distance = 36
      #expect(model.labels?.distance == 36, "somebody has decided")
    }
  }

  @Test("A page that is full to its edge doesn't put the numbers of the other pages on their print")
  func onePageWithoutRoom() async throws {
    let foot: [CoverDesk.Print] = [("Foundry Lane Clinic, 4 Foundry Lane, Maplewood", 190, 38)]
    let full: [CoverDesk.Print] = (0..<59).map {
      ("Row \($0) of a table that fills all of its page, up to the edge", 200, 14 + CGFloat($0) * 13)
    }
    let file = try CoverDesk.pdf([foot, foot, full, foot, foot])
    try await Desk.work(.nothing) { desk in
      let hand = desk.hand
      try #require(hand.open(try desk.files.add(file, named: "Foot.pdf")))
      let model = desk.model
      #expect(hand.press("Numbers"))
      #expect(hand.wait { desk.pages.allSatisfy { model.texts.isRead($0) } })
      @MainActor func isClear(_ page: Page) -> Bool {
        guard let frame = page.number?.frame else { return false }
        return !model.texts.words(on: page).contains { $0.area.intersects(frame) }
      }
      #expect(hand.wait { [0, 1, 3, 4].allSatisfy { isClear(desk.pages[$0]) } })
      #expect(desk.pages[2].number != nil && !isClear(desk.pages[2]))
      model.putLabels()
      #expect([0, 1, 3, 4].allSatisfy { isClear(desk.pages[$0]) })
      #expect(Settled.labels(.numbers)?.distance == 36, "the next document has another foot")
    }
    // If no page has any room, it stays where it was wished for.
    try await Desk.work(.nothing) { desk in
      try #require(desk.hand.open(try desk.files.add(CoverDesk.pdf([full, full]), named: "Table.pdf")))
      desk.model.beginLabels(.numbers)
      #expect(desk.hand.wait { desk.pages.allSatisfy { desk.model.texts.isRead($0) } })
      desk.hand.settle(0.3)
      #expect(desk.model.labels?.distance == 36)
    }
  }

  @Test("After Add one of the new numbers is seen, also where the pages get larger without the margin beside them")
  func numberIsSeenAfterAdd() async throws {
    try await Desk.report(9, size: CGSize(width: 900, height: 600)) { desk in
      let (model, hand) = (desk.model, desk.hand)
      #expect(hand.press("Numbers") || hand.choose("Page Numbers…"))
      hand.settle(1)
      #expect(desk.desk.seesNumber)
      model.putLabels()
      #expect(hand.wait { desk.desk.seesNumber && !desk.desk.isMoving })
      hand.settle(0.6)
      #expect(desk.desk.seesNumber)
    }
  }

  @Test("The paper goes to the number when the panel opens, and Cancel goes back to where somebody was")
  func numberIsSeen() async throws {
    try await Desk.work(.agreement, size: CGSize(width: 1100, height: 640)) { desk in
      let (model, hand) = (desk.model, desk.hand)
      hand.scroll(60, at: CGPoint(x: 500, y: 400))
      hand.settle(0.5)
      let before = desk.desk.origin
      @MainActor func isSeen(_ page: Int) -> Bool {
        guard let frame = desk.pages[page].number?.frame, let sheet = desk.desk.sheet(of: desk.pages[page].id) else {
          return false
        }
        return desk.desk.free.contains(sheet.onDesk(frame))
      }
      #expect(hand.press("Numbers"))
      // The number counts as seen as soon as the paper is on its way there.
      #expect(hand.wait { isSeen(0) && !desk.desk.isMoving } && desk.desk.origin.y > before.y + 50)
      hand.settle(0.6)
      model.labels?.edge = .top
      #expect(hand.wait { isSeen(0) })
      hand.settle(0.6)
      #expect(hand.press("Cancel"))
      #expect(hand.wait { abs(desk.desk.origin.y - before.y) < 2 })
      // Whoever goes on with another tool stays.
      #expect(hand.press("Numbers"))
      #expect(hand.wait { isSeen(0) })
      hand.settle(0.6)
      let there = desk.desk.origin
      model.press(.text)
      hand.settle(0.6)
      #expect(abs(desk.desk.origin.y - there.y) < 2)
    }
  }

  @Test("In one's own words the numbers are pills, and nobody sees or has to know what stands in the file")
  func pillsInOwnWords() async throws {
    try await Desk.onRunLoop {
      let view = PillTextView()
      view.show("Lease, page {n} of {total}")
      #expect(view.written == "Lease, page {n} of {total}" && !view.string.contains("{"))
      #expect(view.accessibilityValue() == "Lease, page number of last number")
      view.setSelectedRange(NSRange(location: 0, length: view.string.utf16.count))
      view.insertText("No. ", replacementRange: view.selectedRange())
      view.insertText(view.pill(.number), replacementRange: view.selectedRange())
      view.insertText(" a", replacementRange: view.selectedRange())
      #expect(view.written == "No. {n} a")
      view.setSelectedRange(NSRange(location: 4, length: 1))
      let board = NSPasteboard(name: NSPasteboard.Name("margin-test-\(UUID().uuidString)"))
      defer { board.releaseGlobally() }
      board.declareTypes([.string], owner: nil)
      #expect(view.writeSelection(to: board, type: .string) && board.string(forType: .string) == "{n}")
      view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
      #expect(view.readSelection(from: board, type: .string) && view.written == "No. {n} a{n}")
    }
  }

  @Test("Every option of the panel is kept as it was chosen")
  func everyOptionIsKept() {
    var choices = LabelChoices(.numbers)
    for format in LabelChoices.Format.allCases {
      choices.choose(format)
      #expect(LabelChoices(PageNumbers(choices)).format == format)
    }
    for edge in [LabelChoices.Edge.top, .bottom] {
      for side in LabelChoices.Side.allCases {
        for pages in LabelChoices.Pages.allCases {
          for colour in LabelChoices.Colour.allCases {
            (choices.edge, choices.side, choices.pages, choices.colour) = (edge, side, pages, colour)
            (choices.from, choices.to, choices.start, choices.countsLeftOut) = (2, 7, 12, true)
            (choices.font, choices.matchesPage, choices.size) = ("Georgia", false, 14)
            (choices.isBold, choices.hasGround, choices.distance) = (true, true, 50)
            choices.words = "Lease · page {n} of {total}"
            #expect(LabelChoices(PageNumbers(choices)) == choices)
          }
        }
      }
    }
    var watermark = LabelChoices(.watermark)
    for strength in LabelChoices.Strength.allCases {
      for isAcross in [true, false] {
        (watermark.strength, watermark.isAcross, watermark.edge, watermark.size) = (strength, isAcross, .top, 72)
        #expect(LabelChoices(Watermark(watermark)) == watermark)
      }
    }
    // A watermark has no white ground.
    watermark.hasGround = true
    #expect(!Watermark(watermark).look.hasGround)
  }
}

extension Mark {
  fileprivate var stampWords: String? { if case .stamp(let stamp) = kind { stamp.text } else { nil } }
}
