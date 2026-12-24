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

  @Test(
    "A watermark is chosen in the same panel, is taken near its middle, and numbers that are only tried never leave")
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
      // Tried in the margin, but a copy is made of what is on the pages.
      model.labels?.words = "SECRET"
      #expect(desk.pages[0].watermark != nil)
      model.send(aim: .save)
      #expect(model.labels == nil)
      #expect(hand.wait(40) { model.checked != nil })
      let copy = try #require(model.checked)
      #expect(copy.pages.allSatisfy { $0.watermark?.stampWords == "DRAFT" })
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
      #expect(ToolbarPart.hint(for: model) == Words.current.tools.hints(model.litTool))
    }
  }

  @Test("Pages carried out of the window while the panel is open have what was added, and nothing that is only tried")
  func carriedPagesHaveWhatWasAdded() async throws {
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
      #expect(handedOver.map(\.id) == [desk.pages[1].id] && handedOver[0].number?.note?.text == "Page 2")
      model.cancelLabels()
      model.beginLabels(.watermark)
      #expect(desk.pages[0].watermark != nil)
      #expect(stage.carryOut([desk.pages[0].id], to: .zero))
      #expect(handedOver[0].watermark == nil && handedOver[0].number?.note?.text == "Page 1")
      #expect(model.labels?.kind == .watermark && desk.pages[0].watermark != nil, "the panel stays as it is")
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
