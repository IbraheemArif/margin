import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

// The cards that hang from the bar, and how answers look.
extension WindowTests {
  @Test("Everything on the cards is in the menus too, has a name, and opens with one press")
  func cards() async throws {
    try await Desk.report(3) { desk in
      let (hand, controller) = (desk.hand, desk.hand.controller)
      let menus = MainMenu.make(for: AppDelegate(engines: .standIns()))
      func actions(_ menu: NSMenu) -> Set<Selector> {
        menu.items.reduce(into: []) { found, item in
          if let action = item.action { found.insert(action) }
          if let more = item.submenu { found.formUnion(actions(more)) }
        }
      }
      let known = actions(menus)
      for card in BarCard.allCases {
        #expect(hand.press(card.name))
        #expect(controller.state.card?.card == card)
        let content = controller.content(of: card)
        let items = content.layouts + content.groups.flatMap(\.items)
        #expect(Set(items.map(\.id)).count == items.count && items.allSatisfy { !$0.title.isEmpty })
        #expect(
          content.groups.flatMap(\.items).allSatisfy {
            $0.art != nil || NSImage(systemSymbolName: $0.symbol, accessibilityDescription: nil) != nil
          })
        for item in items { #expect(controller.action(of: item).map(known.contains) == true, "\(item.id)") }
      }
      hand.press(.escape)
      #expect(controller.state.card == nil)

      // Turning is often done twice, so the card stays.
      let page = try #require(desk.model.currentPage)
      hand.press("Pages")
      hand.settle(0.3)
      for times in 1...2 {
        #expect(hand.press("Turn right"))
        #expect(desk.model.page(page)?.turn.count == times && controller.state.card != nil)
      }
      // A press beside it only closes it.
      let marks = desk.model.packet.pages.map(\.marks.count)
      hand.click(CGPoint(x: 700, y: 700))
      #expect(hand.wait { controller.state.card == nil } && desk.model.packet.pages.map(\.marks.count) == marks)
      hand.settle(0.5)

      #expect(hand.press("Magnifier") && desk.desk.lensIsOpen && desk.desk.place.hasLens)
      #expect(hand.press("Magnifier") && !desk.desk.lensIsOpen)
    }
  }

  @Test("All answers on a form look alike: like the form, or the way somebody chose")
  func formLook() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.form)
      #expect(first.hand.wait(20) { !first.model.allBlanks.isEmpty })
      let model = first.model
      let places = model.allBlanks.filter { $0.blank.kind == .line }.prefix(2).map(\.place)
      #expect(places.count == 2)
      for place in places { model.write("Nora", in: place) }
      @MainActor func looks() -> [PrintLook?] { places.map { model.answer(in: $0)?.answer?.look } }
      let matched = looks()
      #expect(matched[0] != nil && matched[0] == matched[1])

      #expect(model.styledTool != .fill, "nobody is writing yet")
      model.goToBlank(places[0])
      #expect(model.styledTool == .fill && model.options.text.matches)
      var options = model.options
      options.text.font = "Georgia"
      model.setOptions(options)
      #expect(looks().allSatisfy { $0?.font == "Georgia" } && !model.options.text.matches)
      #expect(model.options.text.font == "Georgia")
      options = model.options
      options.text.isBold = true
      model.setOptions(options)
      #expect(looks().allSatisfy { $0?.font == "Georgia" && $0?.isBold == true })
      #expect(first.quit())

      let second = shelf.sit()
      second.hand.open(shelf.files.form)
      #expect(second.hand.wait(20) { !second.model.allBlanks.isEmpty })
      let third = try #require(second.model.allBlanks.filter { $0.blank.kind == .line }.dropFirst(2).first?.place)
      second.model.write("Nora", in: third)
      #expect(second.model.answer(in: third)?.answer?.look?.font == "Georgia", "the next time as well")
      second.model.goToBlank(third)
      options = second.model.options
      options.text.matches = true
      second.model.setOptions(options)
      #expect(second.model.answer(in: places[0])?.answer?.look == matched[0] && second.model.options.text.matches)
    }
  }

  @Test("The swatch of the pen is marked as long as nothing else is known, and none while answers take the form's ink")
  func answerInk() async throws {
    try await Desk.work(.form) { desk in
      let model = desk.model
      #expect(desk.hand.wait(20) { !model.allBlanks.isEmpty })
      let place = try #require(model.allBlanks.first { $0.blank.kind == .line }?.place)
      model.write("Nora", in: place)
      model.goToBlank(place)
      #expect(model.styledTool == .fill && model.swatches == Swatch.forAnswers && model.swatches.first == .pen)
      #expect(model.options.text.matches && model.answer(in: place)?.answer?.look?.colour != nil)
      #expect(model.options.text.colour == nil, "the ink of the print isn't one to choose from")

      desk.set { $0.text.matches = false }
      #expect(model.answer(in: place)?.answer?.look?.colour == nil && model.options.text.colour == .pen)
      desk.set { $0.text.colour = .black }
      #expect(model.options.text.colour == .black)
      #expect(model.answer(in: place)?.answer?.look?.colour == PaperColour(red: 0, green: 0, blue: 0))

      desk.set { $0.text.matches = true }
      #expect(model.options.text.colour == nil)
      desk.set { $0.text.colour = .pen }
      #expect(model.answer(in: place)?.answer?.look?.colour == PaperColour(red: 35, green: 50, blue: 74))
      #expect(model.options.text.colour == .pen && !model.options.text.matches)
      model.endTyping()
      model.choose(.draw)
      #expect(model.swatches == Swatch.standard)
    }
  }

  @Test("The few words about each thing on a card fit on one line, also beside its key")
  func cardsFit() async throws {
    try await Desk.report(3) { desk in
      let before = NSApplication.shared.mainMenu
      NSApplication.shared.mainMenu = MainMenu.make(for: AppDelegate(engines: .standIns()))
      defer { NSApplication.shared.mainMenu = before }
      for card in BarCard.allCases {
        let items = desk.hand.controller.content(of: card).groups.flatMap(\.items)
        #expect(items.contains { $0.key != nil } && items.allSatisfy { $0.detail != nil })
        for item in items { #expect(CardMeasure.fits(item, scale: 1), "\(item.title)") }
        #expect(CardMeasure.rowHeight(for: items, scale: 1) == 45)
      }
    }
  }

  @Test("On a scanned form answers have a plain font, and not the one of the Mac's own buttons")
  func formLookOnAScan() async throws {
    let words = [
      PageWord("Name", in: CGRect(x: 50, y: 500, width: 40, height: 12), line: 0, style: .guessed(height: 12)),
      PageWord("TERMS", in: CGRect(x: 50, y: 100, width: 400, height: 40), line: 1, style: .guessed(height: 40)),
    ]
    let style = try #require(words.style(labelling: [CGRect(x: 100, y: 498, width: 200, height: 18)]))
    #expect(style.font == "Helvetica" && style.size < 11, "the label beside it counts, and not the title below")
  }

  @Test("Filling in all moves only the view of the paper, and puts it back as it was")
  func closeUp() async throws {
    try await Desk.work(.form) { desk in
      let (model, controller) = (desk.model, desk.desk)
      let (zoom, origin) = (controller.layout.zoom, controller.origin)
      let paper = controller.view.paper
      model.take(.fillIn)
      #expect(desk.hand.wait(5) { controller.closeUp?.view.scale ?? 1 > 1.2 })
      #expect(controller.layout.zoom == zoom && controller.origin == origin, "nothing is laid out again")
      #expect(paper.allSatisfy { $0.transform.m11 > 1.2 && $0.animation(forKey: "flight") != nil })
      #expect(desk.hand.wait(30) { !model.isWalking && controller.closeUp == nil })
      #expect(paper.allSatisfy { CATransform3DIsIdentity($0.transform) && $0.animation(forKey: "flight") == nil })
      #expect(controller.layout.zoom == zoom && controller.isSharp || desk.hand.wait(5) { controller.isSharp })
    }
  }
}

@Suite struct CloseUpPathTests {
  @Test func beginsAndEndsWhereItShouldAndRisesOnALongWay() {
    let start = CloseUp.View(middle: CGPoint(x: 100, y: 100), scale: 2.4)
    let near = CloseUp.View(middle: CGPoint(x: 160, y: 130), scale: 2.4)
    let far = CloseUp.View(middle: CGPoint(x: 300, y: 4_000), scale: 2.4)
    for end in [near, far, CloseUp.View(middle: start.middle, scale: 1)] {
      let path = CloseUpPath(from: start, to: end, width: 1_000)
      #expect(path.view(at: 1) == end && path.length > 0 && path.length.isFinite)
      let first = path.view(at: 0)
      #expect(abs(first.middle.x - 100) < 0.01 && abs(first.middle.y - 100) < 0.01 && abs(first.scale - 2.4) < 0.001)
    }
    #expect(CloseUpPath(from: start, to: near, width: 1_000).view(at: 0.5).scale > 2.2, "a short way stays level")
    #expect(CloseUpPath(from: start, to: far, width: 1_000).view(at: 0.5).scale < 1)
  }
}

extension WindowTests {
  @Test("The options never rise over the blank that was clicked")
  func optionsMakeRoom() async throws {
    try await Desk.work(.form) { desk in
      let (model, controller) = (desk.model, desk.desk)
      let place = try #require(model.allBlanks.first { $0.blank.kind == .line })
      let sheet = try #require(controller.sheet(of: place.place.page))
      // Just over the tray, where the options will be.
      let tray = try #require(controller.covers().map(\.maxY).max())
      let blank = sheet.onDesk(place.blank.area)
      controller.scroll(to: CGPoint(x: 0, y: blank.maxY - (controller.viewport.height - tray) + 12))
      desk.hand.settle(0.2)
      let before = controller.origin.y
      model.goToBlank(place.place, isInView: true)
      desk.hand.settle(0.8)
      let strip = try #require(controller.covers().map(\.maxY).max())
      #expect(strip > tray + 20, "the options are there")
      let foot = controller.viewport.height - (sheet.onDesk(place.blank.area).maxY - controller.origin.y)
      #expect(
        foot >= strip - 1 || controller.origin.y <= before, "\(foot) over the foot, and the options reach \(strip)")
    }
  }
}

extension WindowTests {
  @Test("The words in the bar stay where they are, whatever is said beside the name")
  func barStaysPut() async throws {
    try await Desk.report(1) { desk in
      let hand = desk.hand
      @MainActor func place() -> CGFloat? {
        guard hand.press("View") else { return nil }
        defer {
          hand.press(.escape)
          hand.settle(0.4)
        }
        return hand.controller.state.card?.middle
      }
      let before = try #require(place())
      desk.model.add(.box(CGRect(x: 80, y: 500, width: 60, height: 40)), to: desk.model.packet.pages[0].id)
      hand.settle(0.3)
      #expect(desk.model.hasWork, "there is a word on how it is kept now")
      #expect(try #require(place()) == before)
      // The words aren't equally long, so the one in the middle isn't quite there.
      #expect(abs(before - hand.window.frame.width / 2) < 20)
    }
  }
}
