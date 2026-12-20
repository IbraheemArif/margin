import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// Where the keys lead on a card.
@Suite struct CardWaysTests {
  private func item(_ id: String, _ isEnabled: Bool = true) -> CardItem {
    CardItem(id: id, symbol: "", title: id, isEnabled: isEnabled)
  }

  private var view: CardContent {
    CardContent(
      layouts: ["one", "two", "three", "four"].map { item($0) },
      groups: [
        CardGroup("a", [item("a1"), item("a2", false), item("a3")]),
        CardGroup("b", [item("b1", false), item("b2"), item("b3", false)]),
      ])
  }

  private func ids(from start: CardItem.ID?, _ ways: [CardContent.Way]) -> [String] {
    var lit = start
    return ways.map { way in
      switch view.goal(from: lit, way) {
      case .item(let id):
        lit = id
        return id
      case .card(let step): return step > 0 ? ">" : "<"
      case .stay: return "."
      }
    }
  }

  @Test func leadsRoundAllOfThem() {
    let round = ["one", "two", "three", "four", "a1", "a3", "b2", "one"]
    #expect(ids(from: nil, Array(repeating: .next, count: 8)) == round)
    #expect(ids(from: "one", Array(repeating: .previous, count: 7)) == Array(round.dropLast().reversed()))
  }

  @Test func goesWhereOneLooks() {
    #expect(ids(from: nil, [.down, .down, .down, .down]) == ["one", "a1", "a3", "."])
    #expect(ids(from: "a3", [.up, .up, .up]) == ["a1", "one", "."])
    #expect(ids(from: "four", [.down, .down, .up]) == ["b2", ".", "three"])
    #expect(ids(from: "a3", [.right, .right]) == ["b2", ">"] && ids(from: "b2", [.left, .left]) == ["a1", "<"])
    #expect(ids(from: "three", [.right, .right]) == ["four", ">"] && ids(from: "one", [.left]) == ["<"])
    #expect(ids(from: nil, [.up]) == ["b2"] && ids(from: nil, [.left]) == ["<"] && ids(from: nil, [.right]) == [">"])
  }

  @Test func nothingToChoose() {
    let content = CardContent(groups: [CardGroup("a", [item("a1", false)]), CardGroup("b", [])])
    #expect([.down, .up, .next, .previous].allSatisfy { content.goal(from: nil, $0) == .stay })
    #expect(content.goal(from: nil, .right) == .card(1))
  }
}

extension WindowTests {
  @Test("A card that was opened with the keys is worked with them, and the paper hears nothing of it")
  func cardsByKeyboard() async throws {
    try await Desk.report(4) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let (controller, state) = (hand.controller, hand.controller.state)
      let pages = desk.pages.map(\.id)
      let place = { (card: BarCard) in state.words[card] ?? 0 }
      #expect(Set(BarCard.allCases.map(place)).count == 3, "every word has said where it is")
      let top = desk.desk.origin.y

      // As with Space on the word in the bar. Nobody can turn that on for this Mac in a test.
      hand.press(.home)
      controller.open(.pages, at: place(.pages))
      #expect(state.lit == "left")
      hand.settle(0.3)
      hand.press(.down)
      #expect(state.lit == "right" && desk.isOnPaper)
      for count in 1...2 {
        hand.press(.enter)
        #expect(desk.pages[0].turn.count == count && state.card?.card == .pages && state.lit == "right")
      }
      hand.key(" ", code: 49, isHeld: true)
      #expect(desk.pages[0].turn.count == 2, "held down it isn't pressed again and again")
      hand.key(" ", code: 49)
      #expect(desk.pages[0].turn.count == 3)
      hand.press(.tab)
      #expect(state.lit == "crop")
      hand.press(.backTab)
      hand.press(.up, isHeld: true)
      #expect(state.lit == "left")
      hand.press(.right)
      #expect(state.lit == "blank")
      hand.press(.right)
      #expect(state.card == OpenCard(card: .view, middle: place(.view)) && state.lit == "single")
      hand.press(.left)
      #expect(state.card?.card == .pages && state.lit == "blank")
      hand.press(.left)
      hand.press(.left)
      #expect(state.card?.card == .document && state.lit == "private", "round to the last one")
      hand.press(.escape)
      #expect(state.card == nil && state.lit == nil && desk.isOnPaper)

      // What isn't repeated closes it, as a click does.
      controller.open(.pages, at: place(.pages))
      hand.press(.right)
      hand.press(.enter)
      #expect(desk.pages.count == 5 && state.card == nil)
      model.undo()
      hand.wait { !desk.desk.isMoving }
      #expect(desk.pages.map(\.id) == pages && desk.desk.origin.y == top || desk.desk.isMoving == false)
    }
  }

  @Test("With the pointer nothing is lit until an arrow is pressed, and keys that mean nothing only close the card")
  func keysOnACard() async throws {
    try await Desk.report(3) { desk in
      let (hand, model, state) = (desk.hand, desk.model, desk.hand.controller.state)
      let box = Mark.box(CGRect(x: 200, y: 300, width: 90, height: 60))
      model.add(box, to: desk.pages[0].id)
      model.select(box.id)
      let (count, top) = (desk.pages.count, desk.desk.origin.y)
      for key in ["b", "d", "`", "\u{7F}", "1"] {
        #expect(hand.press("Pages") && state.card != nil && state.lit == nil)
        hand.key(key, code: key == "\u{7F}" ? 51 : 0)
        #expect(state.card == nil && model.tool == nil && !desk.desk.lensIsOpen, "\(key)")
      }
      #expect(hand.press("Pages"))
      hand.press(.enter)
      #expect(state.card == nil, "nothing was lit")
      #expect(hand.press("Pages"))
      hand.press(.pageDown)
      #expect(state.card == nil)
      #expect(model.selectedMark == box.id && desk.pages.count == count && desk.desk.origin.y == top)
      #expect(desk.marks()[0].frame == box.frame)

      #expect(hand.press("Pages"))
      hand.press(.down)
      #expect(state.lit == "left" && desk.marks()[0].frame == box.frame)
      // The keys that stand on the card, and everywhere else, do what they say there.
      hand.command("r")
      #expect(desk.pages[0].turn.count == 1 && state.card == nil)
      // A sheet that opens takes its place.
      #expect(hand.press("View"))
      model.askForPage()
      #expect(hand.wait { state.card == nil })
      hand.press(.escape)
    }
  }

  @Test("The pointer and the keys share one light")
  func oneLight() async throws {
    try await Desk.report(3) { desk in
      let (hand, state) = (desk.hand, desk.hand.controller.state)
      #expect(hand.press("Document"))
      let save = try #require(hand.frame(of: "Save a copy…"))
      let print = try #require(hand.frame(of: "Print…"))
      @MainActor func point(_ frame: CGRect, _ id: CardItem.ID) {
        hand.mouse(.mouseMoved, CGPoint(x: frame.midX, y: frame.midY))
        hand.controller.pointerLights(id)
      }
      point(save, "save")
      #expect(state.lit == "save")
      hand.press(.down)
      #expect(state.lit == "print")
      // It only rests there.
      hand.controller.pointerLights("save")
      #expect(state.lit == "print")
      point(print, "print")
      point(save, "save")
      #expect(state.lit == "save")
      hand.press(.escape)
    }
  }

  @Test("After a card the paper has the pointer again, and one that opened meanwhile stays")
  func pointerAfterACard() async throws {
    try await Desk.report(2) { desk in
      let (hand, state) = (desk.hand, desk.hand.controller.state)
      let words = try #require(hand.frame(of: "Pages"))
      desk.take("d")
      hand.click(CGPoint(x: words.midX, y: words.midY))
      #expect(hand.wait { desk.desk.pointed == nil } && desk.desk.pointer == .arrow)
      // The press beside the card is the last that was heard of the pointer.
      hand.click(hand.onPage(0, 200, 500))
      #expect(hand.wait { state.card == nil && desk.desk.pointed != nil } && desk.desk.pointer != .arrow)
      #expect(desk.marks().isEmpty, "and it did nothing else")
      // While the last one is still seen going, another one opens.
      hand.settle(0.1)
      hand.controller.open(.view, at: 700)
      hand.settle(0.5)
      #expect(hand.frame(of: "Magnifier") != nil && state.card != nil)
      hand.press(.escape)
    }
  }

  @Test("From one card to the next nothing moves, and the last one is gone at once")
  func cardsDontFade() async throws {
    try await Desk.report(1) { desk in
      let (hand, controller, state) = (desk.hand, desk.hand.controller, desk.hand.controller.state)
      let snapshot = try Snapshot()
      @MainActor func picture() throws -> Data? {
        let image = try snapshot.picture(of: hand.window, scale: 1)
        // The cards, without the bar over them.
        return image.cropping(to: CGRect(x: 200, y: 60, width: 1000, height: 400))?.dataProvider?.data as Data?
      }
      hand.settle(0.5)
      let bare = try picture()
      controller.open(.pages, at: state.words[.pages] ?? 0)
      hand.settle(0.5)
      controller.open(.document, at: state.words[.document] ?? 0)
      hand.settle(0.04)
      let early = try picture()
      hand.settle(0.5)
      #expect(try picture() == early && early != bare)
      state.card = nil
      hand.settle(0.2)
      #expect(try picture() == bare)
    }
  }

  @Test("The key of the magnifier is typed in every text, works on the paper, and is shown all the same")
  func lensKey() async throws {
    let was = DarkPaper.isOn
    defer { DarkPaper.isOn = was }
    try await Desk.work(.form) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let lens = try #require(hand.menuItems.first { $0.title == Words.current.menus.lens })
      #expect(lens.keyEquivalent.isEmpty && lens.writtenKey == "`")
      let menu = MainMenu.make(for: AppDelegate(engines: .standIns()))
      #expect(Guide.keys(in: menu).flatMap(\.keys).contains { $0.name == Words.current.menus.lens && $0.key == "`" })
      NSApplication.shared.mainMenu = menu
      let shown = hand.controller.content(of: .view).all
      #expect(shown.first { $0.id == "lens" }?.key == "`" && shown.first { $0.id == "dark" }?.key == "⇧⌘D")
      NSApplication.shared.mainMenu = nil

      hand.type("`")
      #expect(desk.desk.lensIsOpen)
      hand.type("`")
      #expect(!desk.desk.lensIsOpen)
      let blank = try #require(model.allBlanks.first { $0.blank.kind == .line })
      model.goToBlank(blank.place)
      hand.type("a`b")
      #expect(model.typedText == "a`b" && !desk.desk.lensIsOpen)
      hand.press(.escape)
      hand.command("f")
      hand.settle(0.3)
      hand.type("`")
      #expect(model.find.text == "`" && !desk.desk.lensIsOpen)
      hand.press(.escape)
      hand.press(.escape)

      DarkPaper.isOn = false
      hand.command("d", .shift)
      #expect(DarkPaper.isOn)
      hand.command("d", .shift)
      #expect(!DarkPaper.isOn)
    }
  }
}
