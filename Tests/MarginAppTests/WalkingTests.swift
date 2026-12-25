import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

// A press while things are written one after another, and how the paper makes room.
extension WindowTests {
  /// Where a box to tick is in the window, and the box.
  private func box(_ desk: Desk) throws -> (place: CGPoint, blank: BlankPlace) {
    let found = try #require(desk.model.allBlanks.first { $0.blank.kind == .tick })
    let area = found.blank.area
    return (desk.hand.onPage(0, area.midX, desk.pages[0].size.height - area.midY), found.place)
  }

  @Test(
    "A press on what moves while everything is filled in only finishes it, whichever button it is",
    arguments: Movement.allCases)
  func pressWhileWalking(_ movement: Movement) async throws {
    try await Desk.work(.form, movement) { desk in
      let (hand, model, state) = (desk.hand, desk.model, desk.hand.controller.state)
      let box = try box(desk)
      let word = try #require(hand.frame(of: "Pages"))
      model.useTheRest()
      #expect(hand.wait(20) { !model.isWalking && desk.desk.closeUp == nil })
      let count = desk.marks().count
      let before = (model.tool, model.activeBlank)
      #expect(count > 2)

      let middle = { (frame: CGRect) in CGPoint(x: frame.midX, y: frame.midY) }
      let margin = CGPoint(x: hand.window.frame.width - 120, y: 500)
      for (place, button) in [
        (box.place, NSEvent.EventType.leftMouseDown), (middle(word), .leftMouseDown),
        (margin, .leftMouseDown), (box.place, .rightMouseDown),
      ] {
        model.undo()
        #expect(desk.marks().isEmpty)
        model.useTheRest()
        // With Reduce Motion it is written as well, and nothing comes closer.
        #expect(
          hand.wait(5) { movement == .still ? !desk.marks().isEmpty : desk.desk.closeUp?.view.scale ?? 1 > 1.2 })
        #expect(model.isWalking && (desk.desk.closeUp == nil) == (movement == .still))
        hand.mouse(button, place)
        #expect(!model.isWalking && desk.desk.closeUp == nil && desk.marks().count == count)
        let isLeft = button == .leftMouseDown
        // The hand goes on a little before it lets go. Nobody hears of that either.
        hand.mouse(isLeft ? .leftMouseDragged : .rightMouseDragged, CGPoint(x: place.x + 30, y: place.y + 20))
        #expect(desk.desk.gesture == nil)
        hand.mouse(isLeft ? .leftMouseUp : .rightMouseUp, CGPoint(x: place.x + 30, y: place.y + 20))
        hand.settle(0.3)
        #expect(desk.marks().count == count && model.answer(in: box.blank) == nil && state.card == nil)
        #expect(model.remark == nil && !model.hasSelection && model.tool == before.0 && model.activeBlank == before.1)
      }
      // The next one is a press like any other.
      hand.click(box.place)
      #expect(model.answer(in: box.blank) != nil)
    }
  }

  @Test(
    "The same is true after the last thing is written, and while the view flies back", arguments: Movement.allCases)
  func pressWhileFlyingBack(_ movement: Movement) async throws {
    try await Desk.work(.form, movement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let box = try box(desk)
      model.useTheRest()
      let isLast = hand.wait(20) { model.isWalking && model.stepsLeft.isEmpty }
      #expect(isLast, "it isn't over with the last of them")
      let count = desk.marks().count
      hand.click(box.place, clicks: 2)
      #expect(!model.isWalking && desk.desk.closeUp == nil && desk.marks().count == count)
      #expect(model.message == nil, "what was done can be seen")

      model.undo()
      model.useTheRest()
      if movement == .moves {
        #expect(hand.wait(20) { desk.desk.closeUp?.isReturning == true } && !model.isWalking)
        hand.click(box.place)
        #expect(desk.desk.closeUp == nil && desk.marks().count == count && model.answer(in: box.blank) == nil)
      } else {
        // Nothing flew there, so nothing flies back, and the next press is one like any other.
        #expect(hand.wait(20) { !model.isWalking } && desk.desk.closeUp == nil && desk.marks().count == count)
      }
      #expect(desk.desk.view.paper.allSatisfy { CATransform3DIsIdentity($0.transform) })
      hand.settle(0.3)
      hand.click(box.place)
      #expect(model.answer(in: box.blank) != nil)
    }
  }

  enum Meant: CaseIterable, Sendable { case close, quit, copy, tool, letter, tab, enter, space, escape, delete }

  @Test(
    "A command, a key or a press on the toolbar finishes it and does what it is there for", arguments: Meant.allCases)
  func finishesAndDoesIt(_ meant: Meant) async throws {
    try await Desk.work(.form) { desk in
      let (hand, model) = (desk.hand, desk.model)
      model.useTheRest()
      #expect(hand.wait(5) { !desk.marks().isEmpty } && model.isWalking)
      let left = model.stepsLeft.count
      let all = desk.marks().count + left
      #expect(left > 0)
      @MainActor func key(_ letter: String) throws -> NSEvent {
        try #require(
          NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: hand.window.windowNumber, context: nil, characters: letter,
            charactersIgnoringModifiers: letter, isARepeat: false, keyCode: 0))
      }
      switch meant {
      // The window leaves them to the menu bar, which closes and quits.
      case .close:
        let close = try key("w")
        #expect(!hand.window.performKeyEquivalent(with: close))
      case .quit:
        let quit = try key("q")
        #expect(!hand.window.performKeyEquivalent(with: quit))
      case .copy: hand.command("s")
      case .tool: #expect(hand.press("Draw"))
      case .letter: hand.type("t")
      case .tab: hand.press(.tab)
      case .enter: hand.press(.enter)
      case .space: hand.type(" ")
      case .escape: hand.press(.escape)
      case .delete: hand.press(.delete)
      }
      #expect(!model.isWalking && desk.marks().count == all && desk.desk.closeUp == nil)
      switch meant {
      case .copy:
        #expect(hand.wait(40) { model.checked != nil } && model.checked?.pages.first?.marks.count == all)
      case .tool: #expect(model.litTool == .draw)
      case .letter: #expect(model.litTool == .text)
      case .tab: #expect(model.activeBlank != nil)
      default: #expect(model.tool == .fill && model.activeBlank == nil && model.sheet == nil)
      }
    }
  }

  @Test("Undo and closing the window while it is filled in are about all of it")
  func walkingAndUndo() async throws {
    try await Desk.work(.form) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let all = model.headOffers.count
      model.useTheRest()
      hand.settle(0.3)
      // It is about all of it, whatever was done by then.
      hand.command("z")
      #expect(!model.isWalking && desk.marks().isEmpty && model.message == nil)
      hand.command("z", .shift)
      let filled = desk.marks().count
      #expect(filled > 2)
      hand.command("z")
      #expect(desk.marks().isEmpty && model.headOffers.count == all)
      // From the menu bar, with the pointer.
      model.useTheRest()
      hand.settle(0.3)
      model.undo()
      #expect(!model.isWalking && desk.marks().isEmpty && model.packet.redoName != nil)
      hand.settle(1)
      #expect(desk.marks().isEmpty)

      // All of it stays one step, also after something else was done.
      model.useTheRest()
      model.hurry()
      hand.click(hand.onPage(0, 150, 265))
      hand.type("Olive")
      hand.press(.escape)
      for _ in 0..<2 { model.undo() }
      #expect(desk.marks().isEmpty)
      model.useTheRest()
      #expect(hand.controller.windowShouldClose(hand.window) == false || desk.marks().count == filled)
      #expect(!model.isWalking && desk.marks().count == filled)
    }
  }
}
