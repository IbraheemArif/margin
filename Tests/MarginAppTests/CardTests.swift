import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

// The card that hangs from the bar, and how answers look.
extension WindowTests {
  @Test("Everything on the card is in the menus too, has a name, and opens with one press")
  func card() async throws {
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
      #expect(hand.press("View") && controller.state.card != nil)
      let content = controller.card
      #expect(Set(content.all.map(\.id)).count == content.all.count && content.all.allSatisfy { !$0.title.isEmpty })
      #expect(
        content.groups.flatMap(\.items).allSatisfy {
          $0.art != nil || NSImage(systemSymbolName: $0.symbol, accessibilityDescription: nil) != nil
        })
      for item in content.all { #expect(controller.action(of: item).map(known.contains) == true, "\(item.id)") }
      hand.press(.escape)
      #expect(controller.state.card == nil)

      // A press beside it only closes it.
      #expect(hand.press("View"))
      let marks = desk.model.packet.pages.map(\.marks.count)
      hand.click(CGPoint(x: 500, y: 700))
      #expect(hand.wait { controller.state.card == nil } && desk.model.packet.pages.map(\.marks.count) == marks)
      hand.settle(0.5)

      for isOpen in [true, false] {
        #expect(hand.press("View") && hand.press("Magnifier"))
        #expect(desk.desk.lensIsOpen == isOpen && desk.desk.place.hasLens == isOpen && controller.state.card == nil)
        hand.settle(0.5)
      }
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

      #expect(model.styledTool == .fill && model.options.text.matches, "also before anybody writes")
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
      let items = desk.hand.controller.card.groups.flatMap(\.items)
      #expect(items.contains { $0.key != nil } && items.allSatisfy { $0.detail != nil })
      for item in items { #expect(CardMeasure.fits(item, scale: 1), "\(item.title)") }
      #expect(CardMeasure.rowHeight(for: items, scale: 1) == 45)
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

  @Test("Filling in all moves only the view of the paper, and puts it back as it was", arguments: Movement.allCases)
  func closeUp(_ movement: Movement) async throws {
    try await Desk.work(.form, movement) { desk in
      let (model, controller) = (desk.model, desk.desk)
      let (zoom, origin) = (controller.layout.zoom, controller.origin)
      let paper = controller.view.paper
      model.useTheRest()
      if movement == .moves {
        #expect(desk.hand.wait(5) { controller.closeUp?.view.scale ?? 1 > 1.2 })
        #expect(controller.layout.zoom == zoom && controller.origin == origin, "nothing is laid out again")
        #expect(paper.allSatisfy { $0.transform.m11 > 1.2 && $0.animation(forKey: "flight") != nil })
      } else {
        #expect(desk.hand.wait(5) { !desk.marks().isEmpty } && model.isWalking && controller.closeUp == nil)
        #expect(paper.allSatisfy { CATransform3DIsIdentity($0.transform) && $0.animation(forKey: "flight") == nil })
      }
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
  @Test("The sign for the card keeps its place, whatever is said beside the name")
  func barStaysPut() async throws {
    try await Desk.report(1) { desk in
      let hand = desk.hand
      @MainActor func place() -> CGFloat? {
        guard hand.press("View") else { return nil }
        defer {
          hand.press(.escape)
          hand.settle(0.4)
        }
        return hand.controller.state.card
      }
      let before = try #require(place())
      desk.model.add(.box(CGRect(x: 80, y: 500, width: 60, height: 40)), to: desk.model.packet.pages[0].id)
      hand.settle(0.3)
      #expect(desk.model.hasWork, "there is a word on how it is kept now")
      #expect(try #require(place()) == before)
    }
  }
}
